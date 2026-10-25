import 'package:fluffy_js/src/ast/ast.dart';
import 'package:fluffy_js/src/lexer/lexer_export.dart';

const Map<String, int> _binaryPrecedence = {
  '??': 1,
  '||': 2,
  '&&': 3,
  '|': 4,
  '^': 5,
  '&': 6,
  '==': 7,
  '!=': 7,
  '===': 7,
  '!==': 7,
  '<': 8,
  '>': 8,
  '<=': 8,
  '>=': 8,
  'instanceof': 8,
  'in': 8,
  '<<': 9,
  '>>': 9,
  '>>>': 9,
  '+': 10,
  '-': 10,
  '*': 11,
  '/': 11,
  '%': 11,
  '**': 12,
};

const Set<String> _assignmentOperators = {
  '=',
  '+=',
  '-=',
  '*=',
  '/=',
  '%=',
  '**=',
  '<<=',
  '>>=',
  '>>>=',
  '&=',
  '|=',
  '^=',
  '&&=',
  '||=',
  '??=',
};

/// Function bodies shorter than this many characters are parsed at once
/// instead of being skipped for later, since skipping and reparsing them
/// would cost more than it saves.
const int defaultLazyBodyThreshold = 96;

/// A recursive-descent parser with precedence climbing for expressions.
///
/// Tokens are lexed on demand. With [lazy] set, the body of a large function
/// is skipped without being parsed and parsed when the function is first
/// called, so code a page never runs costs a scan instead of a full parse.
final class Parser {
  Parser(
    this._source, {
    bool lazy = false,
    int lazyThreshold = defaultLazyBodyThreshold,
    NameTable? names,
  }) : _lazy = lazy,
       _lazyThreshold = lazyThreshold,
       _lexer = Lexer(_source, names: names),
       _tokens = [] {
    _cur = _lexNext();
  }

  Parser._tokens(this._source, List<Token> tokens)
    : _lazy = false,
      _lazyThreshold = 0,
      _lexer = null,
      _tokens = tokens {
    _cur = tokens[0];
  }

  Parser._body(
    LazyScript script,
    FunctionNode node,
    LazyBody body,
    int threshold,
  ) : _source = script.source,
      _lazy = true,
      _lazyThreshold = threshold,
      _script = script,
      _lexer = Lexer(
        script.source,
        line: body.line,
        start: body.start,
        names: script.names,
      ),
      _tokens = [] {
    _cur = _lexNext();
    _strict = body.strict;
    _asyncStack
      ..clear()
      ..add(node.isAsync);
    _generatorStack
      ..clear()
      ..add(node.isGenerator);
    _asyncBase = 1;
  }

  /// Parses the skipped body of [node] that [Parser.lazy] left unparsed.
  static List<Stmt> parseLazyBody(FunctionNode node) {
    final body = node.lazy;
    if (body == null) return node.body;
    final parser = Parser._body(body.script, node, body, body.threshold);
    final statements = parser._blockStatements();
    node.isStrict = parser._strict;
    return statements;
  }

  final String _source;
  final bool _lazy;
  final int _lazyThreshold;
  final Lexer? _lexer;
  final List<Token> _tokens;
  late Token _cur;
  var _position = 0;

  /// End offset of the token before the current one.
  var _prevEnd = 0;
  var _noIn = false;
  var _withDepth = 0;

  /// Whether the code being parsed is strict.
  var _strict = false;

  /// Whether the function body parsed last was strict.
  var _lastBodyStrict = false;
  final List<bool> _asyncStack = [false];
  final List<bool> _generatorStack = [false];
  LazyScript? _script;

  /// What the module being parsed collects, or `null` for a script.
  _ModuleBuilder? _module;

  /// Length of [_asyncStack] outside every function, where a module's
  /// top-level `await` lives.
  var _asyncBase = 1;

  Program parseProgram() {
    _strict = _startsWithUseStrict();
    final body = <Stmt>[];
    while (!_atEnd) {
      body.add(_statement());
    }
    return Program(body, isStrict: _strict);
  }

  /// Parses [_source] as an ES module.
  ModuleUnit parseModule() {
    _strict = true;
    final builder = _module = _ModuleBuilder();
    _asyncStack
      ..clear()
      ..add(true);
    final body = <Stmt>[];
    while (!_atEnd) {
      body.add(_statement());
    }
    const line = 1;
    final prologue = <Stmt>[...builder.hostDeclarations];
    for (final (exported, local) in builder.exports) {
      prologue.add(
        ExprStmt(
          line,
          Call(line, Ident(line, '*export'), [
            StringLit(line, exported),
            FunctionExpr(
              line,
              FunctionNode(
                name: '',
                params: [],
                body: [],
                kind: FunctionKind.arrow,
                expressionBody: Ident(line, local),
                line: line,
                isStrict: true,
              ),
            ),
          ]),
        ),
      );
    }
    final isAsync = builder.usesAwait;
    // A module without top-level await is a generator: the first `next` sets
    // up its exports, the second runs it, so a cycle can see hoisted exports.
    if (!isAsync) prologue.add(ExprStmt(line, Yield(line, null)));
    final function = FunctionNode(
      name: 'module',
      params: [
        for (final name in const [
          '*export',
          '*import',
          '*dynamicImport',
          '*meta',
        ])
          PatIdent(line, name),
      ],
      body: [...prologue, ...body],
      kind: FunctionKind.normal,
      isAsync: isAsync,
      isGenerator: !isAsync,
      sourceEnd: _source.length,
      line: line,
      isStrict: true,
    )..importAliases = builder.aliases;
    return ModuleUnit(function, builder.requests, builder.reExports, isAsync);
  }

  // ───────────── token helpers ─────────────

  Token get _current => _cur;

  bool get _atEnd => _cur.type == TokenType.eof;

  Token _lexNext() {
    final lexer = _lexer;
    if (lexer == null) return _tokens.last;
    final token = lexer.next();
    _tokens.add(token);
    return token;
  }

  Token _tokenAt(int index) {
    while (_tokens.length <= index) {
      if (_tokens.last.type == TokenType.eof || _lexer == null) {
        return _tokens.last;
      }
      _lexNext();
    }
    return _tokens[index];
  }

  Token _peekToken([int offset = 1]) => _tokenAt(_position + offset);

  Token _advance() {
    final token = _cur;
    if (token.type == TokenType.eof) return token;
    _prevEnd = token.end;
    _position++;
    _cur = switch (_position < _tokens.length) {
      true => _tokens[_position],
      false => _lexNext(),
    };
    return token;
  }

  void _seek(int position) {
    _position = position;
    _cur = _tokens[position];
    _prevEnd = switch (position > 0) {
      true => _tokens[position - 1].end,
      false => 0,
    };
  }

  bool _isPunct(String value) => _current.isPunct(value);

  bool _isKeyword(String value) => _current.isKeyword(value);

  bool _isIdent(String value) =>
      _current.type == TokenType.identifier && _current.text == value;

  bool _eatPunct(String value) {
    if (!_isPunct(value)) return false;
    _advance();
    return true;
  }

  bool _eatKeyword(String value) {
    if (!_isKeyword(value)) return false;
    _advance();
    return true;
  }

  Token _expectPunct(String value) {
    if (!_isPunct(value)) {
      _fail("Expected '$value' but found '${_describe(_current)}'");
    }
    return _advance();
  }

  Never _fail(String message) =>
      throw JsSyntaxError(message, _current.line, offset: _current.start);

  String _describe(Token token) => switch (token.type) {
    TokenType.eof => 'end of input',
    TokenType.number => '${token.number}',
    _ => token.text,
  };

  void _semicolon() {
    if (_eatPunct(';')) return;
    final ok = _isPunct('}') || _atEnd || _current.newlineBefore;
    if (!ok) _fail("Unexpected token '${_describe(_current)}'");
  }

  String _identifierName() {
    final token = _current;
    final allowed =
        token.type == TokenType.identifier || token.type == TokenType.keyword;
    if (!allowed) _fail('Expected identifier but found ${_describe(token)}');
    _advance();
    return token.text;
  }

  String _bindingName() {
    final token = _current;
    if (token.type != TokenType.identifier) {
      _fail('Expected identifier but found ${_describe(token)}');
    }
    _advance();
    return token.text;
  }

  // ───────────── statements ─────────────

  Stmt _statement() {
    final token = _current;
    final line = token.line;
    switch (token.type) {
      case TokenType.punctuator:
        if (token.text == '{') return _block();
        if (token.text == ';') {
          _advance();
          return Empty(line);
        }
      case TokenType.keyword:
        switch (token.text) {
          case 'var' || 'const':
            return _variableStatement(line);
          case 'function':
            return FunctionDecl(line, _functionNode(isDeclaration: true));
          case 'class':
            return ClassDecl(line, _classNode(isDeclaration: true));
          case 'if':
            return _ifStatement();
          case 'for':
            return _forStatement();
          case 'while':
            return _whileStatement();
          case 'do':
            return _doWhileStatement();
          case 'return':
            return _returnStatement();
          case 'break' || 'continue':
            return _jumpStatement();
          case 'throw':
            return _throwStatement();
          case 'try':
            return _tryStatement();
          case 'switch':
            return _switchStatement();
          case 'with':
            return _withStatement();
          case 'debugger':
            _advance();
            _semicolon();
            return Empty(line);
          case 'import':
            final next = _peekToken();
            if (next.isPunct('(') || next.isPunct('.')) break;
            if (_module == null) {
              _fail('Cannot use import statement outside a module');
            }
            return _importDeclaration();
          case 'export':
            if (_module == null) {
              _fail('Unexpected token export');
            }
            return _exportDeclaration();
        }
      case TokenType.identifier:
        if (token.text == 'let' && _letStartsDeclaration()) {
          return _variableStatement(line);
        }
        if (token.text == 'async' &&
            _peekToken().isKeyword('function') &&
            !_peekToken().newlineBefore) {
          _advance();
          return FunctionDecl(
            line,
            _functionNode(isDeclaration: true, isAsync: true),
          );
        }
        if (_peekToken().isPunct(':')) {
          final label = _advance().text;
          _advance();
          return Labeled(line, label, _statement());
        }
      default:
        break;
    }
    final expression = _expression();
    _semicolon();
    return ExprStmt(line, expression);
  }

  // ───────────── modules ─────────────

  /// A name in an import or export list: an identifier, keyword or string.
  String _moduleName() {
    if (_current.type == TokenType.string) return _advance().text;
    return _identifierName();
  }

  Stmt _importDeclaration() {
    final module = _module;
    if (module == null) _fail('Cannot use import statement outside a module');
    final line = _advance().line;
    if (_current.type == TokenType.string) {
      module.request(_advance().text);
      _semicolon();
      return Empty(line);
    }
    String? defaultName;
    String? namespaceName;
    final named = <(String, String)>[];
    if (_current.type == TokenType.identifier) {
      defaultName = _advance().text;
      _eatPunct(',');
    }
    if (_eatPunct('*')) {
      if (!_isIdent('as')) _fail("Expected 'as'");
      _advance();
      namespaceName = _identifierName();
    } else if (_eatPunct('{')) {
      while (!_isPunct('}')) {
        final imported = _moduleName();
        var local = imported;
        if (_isIdent('as')) {
          _advance();
          local = _identifierName();
        }
        named.add((imported, local));
        if (!_isPunct('}')) _expectPunct(',');
      }
      _expectPunct('}');
    }
    if (!_isIdent('from')) _fail("Expected 'from'");
    _advance();
    if (_current.type != TokenType.string) _fail('Expected a module specifier');
    final request = _advance().text;
    _semicolon();
    final host = '*imp${module.hosts++}';
    module.request(request);
    module.hostDeclarations.add(
      VarDecl(line, VarKind.constKind, [
        Declarator(
          PatIdent(line, host),
          Call(line, Ident(line, '*import'), [StringLit(line, request)]),
        ),
      ]),
    );
    if (defaultName != null) {
      module.aliases.add(ImportAlias(defaultName, host, 'default'));
    }
    if (namespaceName != null) {
      module.aliases.add(ImportAlias(namespaceName, host, '*'));
    }
    for (final (imported, local) in named) {
      module.aliases.add(ImportAlias(local, host, imported));
    }
    return Empty(line);
  }

  void _patternNames(Pattern? pattern, List<String> names) {
    switch (pattern) {
      case PatIdent():
        names.add(pattern.name);
      case PatDefault():
        _patternNames(pattern.target, names);
      case PatArray():
        for (final element in pattern.elements) {
          _patternNames(element, names);
        }
        _patternNames(pattern.rest, names);
      case PatObject():
        for (final property in pattern.properties) {
          _patternNames(property.value, names);
        }
        _patternNames(pattern.rest, names);
      default:
        break;
    }
  }

  Stmt _exportDeclaration() {
    final module = _module;
    if (module == null) _fail('Unexpected token export');
    final line = _advance().line;
    if (_isKeyword('default')) {
      _advance();
      final isAsyncFunction =
          _isIdent('async') &&
          _peekToken().isKeyword('function') &&
          !_peekToken().newlineBefore;
      if (_isKeyword('function') || isAsyncFunction) {
        if (isAsyncFunction) _advance();
        final node = _functionNode(isAsync: isAsyncFunction);
        if (node.name.isEmpty) node.name = '*default';
        node.isDeclaration = true;
        module.exports.add(('default', node.name));
        return FunctionDecl(line, node);
      }
      if (_isKeyword('class')) {
        final node = _classNode();
        if (node.name.isEmpty) node.name = '*default';
        module.exports.add(('default', node.name));
        return ClassDecl(line, node);
      }
      final value = _assignment();
      _semicolon();
      module.exports.add(('default', '*default'));
      return VarDecl(line, VarKind.constKind, [
        Declarator(PatIdent(line, '*default'), value),
      ]);
    }
    if (_eatPunct('*')) {
      var exported = '*';
      if (_isIdent('as')) {
        _advance();
        exported = _moduleName();
      }
      if (!_isIdent('from')) _fail("Expected 'from'");
      _advance();
      final request = _advance().text;
      _semicolon();
      module.request(request);
      module.reExports.add(ReExport(exported, '*', request));
      return Empty(line);
    }
    if (_eatPunct('{')) {
      final pairs = <(String, String)>[];
      while (!_isPunct('}')) {
        final local = _moduleName();
        var exported = local;
        if (_isIdent('as')) {
          _advance();
          exported = _moduleName();
        }
        pairs.add((exported, local));
        if (!_isPunct('}')) _expectPunct(',');
      }
      _expectPunct('}');
      if (_isIdent('from')) {
        _advance();
        final request = _advance().text;
        module.request(request);
        for (final (exported, local) in pairs) {
          module.reExports.add(ReExport(exported, local, request));
        }
      } else {
        module.exports.addAll(pairs);
      }
      _semicolon();
      return Empty(line);
    }
    final declaration = _statement();
    final names = <String>[];
    switch (declaration) {
      case VarDecl():
        for (final declarator in declaration.declarations) {
          _patternNames(declarator.target, names);
        }
      case FunctionDecl():
        names.add(declaration.function.name);
      case ClassDecl():
        names.add(declaration.classNode.name);
      default:
        _fail('Unexpected export');
    }
    for (final name in names) {
      module.exports.add((name, name));
    }
    return declaration;
  }

  bool _letStartsDeclaration() {
    final next = _peekToken();
    if (next.type == TokenType.identifier) return true;
    return next.isPunct('[') || next.isPunct('{');
  }

  Block _block() {
    final line = _current.line;
    _expectPunct('{');
    final body = <Stmt>[];
    while (!_isPunct('}')) {
      if (_atEnd) _fail("Expected '}'");
      body.add(_statement());
    }
    _advanceStatementBrace();
    return Block(line, body);
  }

  /// Steps past a `}` that ends a statement, so a slash after it starts a
  /// regular expression, as in `function f() {} /x/.test(s)`.
  void _advanceStatementBrace() {
    final lexer = _lexer;
    if (lexer == null) {
      _advance();
      return;
    }
    lexer.statementBraceBefore = true;
    try {
      _advance();
    } finally {
      lexer.statementBraceBefore = false;
    }
  }

  VarDecl _variableStatement(int line) {
    final declaration = _variableDeclaration(line);
    _semicolon();
    return declaration;
  }

  VarDecl _variableDeclaration(int line) {
    final keyword = _advance().text;
    final kind = switch (keyword) {
      'var' => VarKind.varKind,
      'const' => VarKind.constKind,
      _ => VarKind.letKind,
    };
    final declarations = <Declarator>[];
    do {
      final target = _bindingPattern();
      Expr? init;
      if (_eatPunct('=')) init = _assignment();
      declarations.add(Declarator(target, init));
    } while (_eatPunct(','));
    return VarDecl(line, kind, declarations);
  }

  Stmt _ifStatement() {
    final line = _advance().line;
    _expectPunct('(');
    final test = _expression();
    _expectPunct(')');
    final consequent = _statement();
    Stmt? alternate;
    if (_eatKeyword('else')) alternate = _statement();
    return If(line, test, consequent, alternate);
  }

  var _withCount = 0;

  Stmt _withStatement() {
    if (_strict) _fail('Strict mode code may not include a with statement');
    final line = _advance().line;
    _expectPunct('(');
    final object = _expression();
    _expectPunct(')');
    _withDepth++;
    final body = _statement();
    _withDepth--;
    return With(line, object, body, '*with${++_withCount}');
  }

  Stmt _whileStatement() {
    final line = _advance().line;
    _expectPunct('(');
    final test = _expression();
    _expectPunct(')');
    return While(line, test, _statement());
  }

  Stmt _doWhileStatement() {
    final line = _advance().line;
    final body = _statement();
    if (!_eatKeyword('while')) _fail("Expected 'while'");
    _expectPunct('(');
    final test = _expression();
    _expectPunct(')');
    _eatPunct(';');
    return DoWhile(line, body, test);
  }

  var _awaitLoops = 0;

  Stmt _forStatement() {
    final line = _advance().line;
    var isAwait = false;
    if (_isIdent('await')) {
      if (!_asyncStack.last) {
        _fail('for await is only valid in async functions');
      }
      _advance();
      isAwait = true;
      if (_asyncStack.length == _asyncBase) _module?.usesAwait = true;
    }
    final statement = _forHeadAndBody(line);
    if (!isAwait) return statement;
    if (statement is! ForIn || !statement.isOf) {
      _fail('for await requires an of loop');
    }
    return _desugarForAwait(line, statement);
  }

  /// `for await (x of source) body` as a loop over `source`'s async iterator,
  /// awaiting each step and closing the iterator when the loop ends early.
  Stmt _desugarForAwait(int line, ForIn loop) {
    final n = ++_awaitLoops;
    final iterator = '*it$n';
    final done = '*done$n';
    final step = '*step$n';
    Ident id(String name) => Ident(line, name);
    Stmt declare(String name, VarKind kind, Expr init) => VarDecl(line, kind, [
      Declarator(PatIdent(line, name), init),
    ]);
    Stmt setDone(bool value) => ExprStmt(
      line,
      Assign(line, '=', PatIdent(line, done), BoolLit(line, value)),
    );
    final value = Member(line, id(step), 'value');
    final binding = switch (loop.declaration) {
      final VarKind kind => VarDecl(line, kind, [
        Declarator(loop.target, value),
      ]),
      null => ExprStmt(line, Assign(line, '=', loop.target, value)),
    };
    final body = Block(line, [
      setDone(true),
      declare(
        step,
        VarKind.constKind,
        Await(line, Call(line, Member(line, id(iterator), 'next'), const [])),
      ),
      If(line, Member(line, id(step), 'done'), Break(line, null), null),
      setDone(false),
      binding,
      loop.body,
    ]);
    final close = Block(line, [
      If(
        line,
        Unary(line, '!', id(done)),
        Block(line, [
          declare(
            '*close$n',
            VarKind.constKind,
            Member(line, id(iterator), 'return'),
          ),
          If(
            line,
            id('*close$n'),
            ExprStmt(
              line,
              Await(
                line,
                Call(line, Member(line, id('*close$n'), 'call'), [
                  id(iterator),
                ]),
              ),
            ),
            null,
          ),
        ]),
        null,
      ),
    ]);
    return Block(line, [
      declare(
        iterator,
        VarKind.letKind,
        Call(line, id('*asyncIterator'), [loop.object]),
      ),
      declare(done, VarKind.letKind, BoolLit(line, false)),
      Try(
        line,
        Block(line, [While(line, BoolLit(line, true), body)]),
        null,
        null,
        close,
      ),
    ]);
  }

  Stmt _forHeadAndBody(int line) {
    _expectPunct('(');
    Stmt? init;
    if (_isPunct(';')) {
      _advance();
      return _forRest(line, null);
    }
    final startsDeclaration =
        _isKeyword('var') ||
        _isKeyword('const') ||
        (_isIdent('let') && _letStartsDeclaration());
    if (startsDeclaration) {
      final keyword = _current.text;
      final kind = switch (keyword) {
        'var' => VarKind.varKind,
        'const' => VarKind.constKind,
        _ => VarKind.letKind,
      };
      final saved = _position;
      _advance();
      final target = _bindingPattern();
      if (_isIdent('of') || _isKeyword('in')) {
        final isOf = _isIdent('of');
        _advance();
        final object = switch (isOf) {
          true => _assignment(),
          false => _expression(),
        };
        _expectPunct(')');
        return ForIn(line, kind, target, object, _statement(), isOf: isOf);
      }
      _seek(saved);
      _noIn = true;
      init = _variableDeclaration(line);
      _noIn = false;
      _expectPunct(';');
      return _forRest(line, init);
    }
    _noIn = true;
    final expression = _expression();
    _noIn = false;
    if (_isIdent('of') || _isKeyword('in')) {
      final isOf = _isIdent('of');
      _advance();
      final object = switch (isOf) {
        true => _assignment(),
        false => _expression(),
      };
      _expectPunct(')');
      return ForIn(
        line,
        null,
        _toPattern(expression),
        object,
        _statement(),
        isOf: isOf,
      );
    }
    _expectPunct(';');
    init = ExprStmt(line, expression);
    return _forRest(line, init);
  }

  Stmt _forRest(int line, Stmt? init) {
    Expr? test;
    if (!_isPunct(';')) test = _expression();
    _expectPunct(';');
    Expr? update;
    if (!_isPunct(')')) update = _expression();
    _expectPunct(')');
    return For(line, init, test, update, _statement());
  }

  Stmt _returnStatement() {
    final line = _advance().line;
    Expr? argument;
    final hasArgument =
        !_isPunct(';') && !_isPunct('}') && !_atEnd && !_current.newlineBefore;
    if (hasArgument) argument = _expression();
    _semicolon();
    return Return(line, argument);
  }

  Stmt _jumpStatement() {
    final token = _advance();
    String? label;
    final hasLabel =
        _current.type == TokenType.identifier && !_current.newlineBefore;
    if (hasLabel) label = _advance().text;
    _semicolon();
    return switch (token.text) {
      'break' => Break(token.line, label),
      _ => Continue(token.line, label),
    };
  }

  Stmt _throwStatement() {
    final line = _advance().line;
    if (_current.newlineBefore) _fail('Illegal newline after throw');
    final argument = _expression();
    _semicolon();
    return Throw(line, argument);
  }

  Stmt _tryStatement() {
    final line = _advance().line;
    final block = _block();
    Pattern? param;
    Block? handler;
    Block? finalizer;
    if (_eatKeyword('catch')) {
      if (_eatPunct('(')) {
        param = _bindingPattern();
        _expectPunct(')');
      }
      handler = _block();
    }
    if (_eatKeyword('finally')) finalizer = _block();
    if (handler == null && finalizer == null) {
      _fail('Missing catch or finally after try');
    }
    return Try(line, block, param, handler, finalizer);
  }

  Stmt _switchStatement() {
    final line = _advance().line;
    _expectPunct('(');
    final discriminant = _expression();
    _expectPunct(')');
    _expectPunct('{');
    final cases = <SwitchCase>[];
    while (!_isPunct('}')) {
      Expr? test;
      if (_eatKeyword('case')) {
        test = _expression();
      } else if (!_eatKeyword('default')) {
        _fail("Expected 'case' or 'default'");
      }
      _expectPunct(':');
      final body = <Stmt>[];
      while (!_isPunct('}') && !_isKeyword('case') && !_isKeyword('default')) {
        body.add(_statement());
      }
      cases.add(SwitchCase(test, body));
    }
    _advance();
    return Switch(line, discriminant, cases);
  }

  // ───────────── patterns ─────────────

  Pattern _bindingPattern() {
    final line = _current.line;
    if (_isPunct('[')) return _arrayPattern();
    if (_isPunct('{')) return _objectPattern();
    return PatIdent(line, _bindingName());
  }

  Pattern _bindingElement() {
    final line = _current.line;
    final target = _bindingPattern();
    if (_eatPunct('=')) return PatDefault(line, target, _assignment());
    return target;
  }

  Pattern _arrayPattern() {
    final line = _advance().line;
    final elements = <Pattern?>[];
    Pattern? rest;
    while (!_isPunct(']')) {
      if (_isPunct(',')) {
        _advance();
        elements.add(null);
        continue;
      }
      if (_eatPunct('...')) {
        rest = _bindingPattern();
        break;
      }
      elements.add(_bindingElement());
      if (!_isPunct(']')) _expectPunct(',');
    }
    _expectPunct(']');
    return PatArray(line, elements, rest);
  }

  Pattern _objectPattern() {
    final line = _advance().line;
    final properties = <PatProperty>[];
    Pattern? rest;
    while (!_isPunct('}')) {
      if (_eatPunct('...')) {
        rest = _bindingPattern();
        break;
      }
      final keyLine = _current.line;
      var computed = false;
      Expr key;
      if (_eatPunct('[')) {
        computed = true;
        key = _assignment();
        _expectPunct(']');
      } else if (_current.type == TokenType.string) {
        key = StringLit(keyLine, _advance().text);
      } else if (_current.type == TokenType.number) {
        key = StringLit(keyLine, _numberKey(_advance()));
      } else {
        key = StringLit(keyLine, _identifierName());
      }
      Pattern value;
      if (_eatPunct(':')) {
        value = _bindingElement();
      } else {
        final name = (key as StringLit).value;
        Pattern target = PatIdent(keyLine, name);
        if (_eatPunct('=')) target = PatDefault(keyLine, target, _assignment());
        value = target;
      }
      properties.add(PatProperty(key, computed, value));
      if (!_isPunct('}')) _expectPunct(',');
    }
    _expectPunct('}');
    return PatObject(line, properties, rest);
  }

  String _numberKey(Token token) {
    final value = token.number;
    if (value is int) return value.toString();
    return value.toString();
  }

  Pattern _toPattern(Expr expression) {
    final line = expression.line;
    switch (expression) {
      case Ident():
        return PatIdent(line, expression.name);
      case Member() || Index():
        return PatExpr(line, expression);
      case Assign():
        if (expression.operator != '=') break;
        final target = expression.target;
        if (target is Pattern) {
          return PatDefault(line, target, expression.value);
        }
      case ArrayLit():
        final elements = <Pattern?>[];
        Pattern? rest;
        for (final element in expression.elements) {
          if (element == null) {
            elements.add(null);
            continue;
          }
          if (element is SpreadElement) {
            rest = _toPattern(element.argument);
            continue;
          }
          elements.add(_toPattern(element));
        }
        return PatArray(line, elements, rest);
      case ObjectLit():
        final properties = <PatProperty>[];
        Pattern? rest;
        for (final property in expression.properties) {
          if (property.spread) {
            rest = _toPattern(property.value);
            continue;
          }
          properties.add(
            PatProperty(
              property.key,
              property.computed,
              _toPattern(property.value),
            ),
          );
        }
        return PatObject(line, properties, rest);
      default:
        break;
    }
    throw JsSyntaxError('Invalid assignment target', line);
  }

  // ───────────── functions & classes ─────────────

  FunctionNode _functionNode({
    bool isDeclaration = false,
    bool isAsync = false,
  }) {
    final startToken = _current;
    final startPosition = switch (isAsync) {
      true => _position - 1,
      false => _position,
    };
    _advance();
    final isGenerator = _eatPunct('*');
    var name = '';
    if (_current.type == TokenType.identifier) name = _advance().text;
    if (isDeclaration && name.isEmpty) {
      _fail('Function statements require a name');
    }
    _asyncStack.add(isAsync);
    _generatorStack.add(isGenerator);
    final paramsFrom = _position;
    final params = _parameters();
    final (body, lazy) = _functionBody(
      from: paramsFrom,
      params: params,
      eager: !isDeclaration && _isLikelyIife(startPosition),
      isStatement: isDeclaration,
    );
    _generatorStack.removeLast();
    _asyncStack.removeLast();
    return FunctionNode(
        name: name,
        params: params,
        body: body,
        kind: FunctionKind.normal,
        isAsync: isAsync,
        isGenerator: isGenerator,
        sourceStart: startToken.start,
        sourceEnd: _prevEnd,
        line: startToken.line,
        isStrict: _lastBodyStrict,
      )
      ..isDeclaration = isDeclaration
      ..lazy = lazy;
  }

  List<Pattern> _parameters() {
    _expectPunct('(');
    final params = <Pattern>[];
    while (!_isPunct(')')) {
      final line = _current.line;
      if (_eatPunct('...')) {
        final target = _bindingPattern();
        params.add(PatDefault(line, target, RestMarker(line)));
        break;
      }
      params.add(_bindingElement());
      if (!_isPunct(')')) _expectPunct(',');
    }
    _expectPunct(')');
    return params;
  }

  /// Parses a function body, or skips it when it is large and [eager] does
  /// not ask for it now. [from] is the token index where the parameters
  /// start, so names in default values count as captured too.
  (List<Stmt>, LazyBody?) _functionBody({
    required int from,
    List<Pattern> params = const [],
    bool eager = false,
    bool isStatement = false,
  }) {
    // `in` is an operator again inside a function written in a `for` header.
    final savedNoIn = _noIn;
    _noIn = false;
    final outerStrict = _strict;
    final lazy = switch (eager) {
      true => null,
      false => _skipBody(from, params, isStatement: isStatement),
    };
    final body = switch (lazy) {
      null => _blockStatements(isStatement: isStatement),
      _ => const <Stmt>[],
    };
    _lastBodyStrict = _strict;
    _strict = outerStrict;
    _noIn = savedNoIn;
    return (body, lazy);
  }

  /// Whether the statements from the current token start with a
  /// `"use strict"` directive, written without escapes.
  bool _startsWithUseStrict() {
    var index = _position;
    while (true) {
      final token = _tokenAt(index);
      if (token.type != TokenType.string) return false;
      final next = _tokenAt(index + 1);
      final semicolon = next.isPunct(';');
      final endsStatement =
          semicolon ||
          next.isPunct('}') ||
          next.type == TokenType.eof ||
          next.newlineBefore;
      if (!endsStatement) return false;
      final isDirective =
          token.end - token.start == 12 && token.text == 'use strict';
      if (isDirective) return true;
      index += switch (semicolon) {
        true => 2,
        false => 1,
      };
    }
  }

  List<Stmt> _blockStatements({bool isStatement = false}) {
    _expectPunct('{');
    if (!_strict && _startsWithUseStrict()) _strict = true;
    final body = <Stmt>[];
    while (!_isPunct('}')) {
      if (_atEnd) _fail("Expected '}'");
      body.add(_statement());
    }
    switch (isStatement) {
      case true:
        _advanceStatementBrace();
      case false:
        _advance();
    }
    return body;
  }

  /// Passes over the body at the current `{` without parsing it, recording
  /// what a later parse needs. Returns null, leaving the parser where it was,
  /// when the body should be parsed now.
  LazyBody? _skipBody(
    int from,
    List<Pattern> params, {
    bool isStatement = false,
  }) {
    final lexer = _lexer;
    if (lexer == null || !_lazy || _withDepth > 0) return null;
    final lookedAhead = _tokens.length != _position + 1;
    if (lookedAhead || !_isPunct('{')) return null;
    for (var index = from; index < _position; index++) {
      final token = _tokens[index];
      if (token.type == TokenType.identifier && token.text == 'eval') {
        return null;
      }
    }
    final open = _cur;
    final mark = lexer.mark();
    final skipped = lexer.skipBlock();
    final names = skipped.names;
    final tooSmall = skipped.end - open.start < _lazyThreshold;
    if (tooSmall || names.contains('eval')) {
      lexer.reset(mark);
      return null;
    }
    // A parameter, or a variable the body declares for itself, hides any
    // outer one of its name, so mentions of it capture nothing.
    final bound = <String>[];
    for (final param in params) {
      _patternNames(param, bound);
    }
    final hidden = {...bound, ...skipped.declared};
    if (hidden.isNotEmpty) names.removeWhere(hidden.contains);
    // Default values run before the body's variables exist, so a name they
    // mention is an outer one even when the body declares it too.
    final ownParams = bound.toSet();
    for (var index = from; index < _position; index++) {
      final token = _tokens[index];
      final isName =
          token.type == TokenType.identifier ||
          (token.type == TokenType.keyword && identical(token.text, 'this'));
      if (!isName || ownParams.contains(token.text)) continue;
      if (!names.contains(token.text)) names.add(token.text);
    }
    _prevEnd = skipped.end;
    _position++;
    lexer.statementBraceBefore = isStatement;
    try {
      _cur = _lexNext();
    } finally {
      lexer.statementBraceBefore = false;
    }
    final script = _script ??= LazyScript(_source, lexer.names);
    return LazyBody(
      script,
      open.start,
      open.line,
      names,
      skipped.appendTargets,
      _lazyThreshold,
      _strict,
    );
  }

  /// Whether the function starting at token [start] is written the way an
  /// immediately invoked one is, `(function () {...})()` or `!function ...`,
  /// so its body will run at once and skipping it would only add work.
  bool _isLikelyIife(int start) {
    if (_immediateArgumentStarts.contains(start)) return true;
    if (start < 1) return false;
    final before = _tokens[start - 1];
    if (before.type == TokenType.keyword) return identical(before.text, 'void');
    if (before.type != TokenType.punctuator) return false;
    if (before.isPunct('!') ||
        before.isPunct('+') ||
        before.isPunct('-') ||
        before.isPunct('~')) {
      return true;
    }
    if (!before.isPunct('(')) return false;
    if (start < 2) return true;
    final outer = _tokens[start - 2];
    return switch (outer.type) {
      TokenType.identifier => false,
      TokenType.punctuator => !(outer.isPunct(')') || outer.isPunct(']')),
      _ => true,
    };
  }

  ClassNode _classNode({bool isDeclaration = false}) {
    final startToken = _current;
    final line = _advance().line;
    var name = '';
    if (_current.type == TokenType.identifier) name = _advance().text;
    if (isDeclaration && name.isEmpty) _fail('Class statements require a name');
    final outerStrict = _strict;
    _strict = true;
    Expr? superClass;
    if (_eatKeyword('extends')) superClass = _leftHandSide();
    _expectPunct('{');
    final members = <ClassMember>[];
    while (!_isPunct('}')) {
      if (_eatPunct(';')) continue;
      members.add(_classMember());
    }
    _advance();
    _strict = outerStrict;
    return ClassNode(
      name: name,
      superClass: superClass,
      members: members,
      line: line,
      sourceStart: startToken.start,
      sourceEnd: _prevEnd,
    );
  }

  ClassMember _classMember() {
    var isStatic = false;
    var isAsync = false;
    var kind = MemberKind.method;
    if (_isIdent('static') &&
        !_peekToken().isPunct('(') &&
        !_peekToken().isPunct('=')) {
      _advance();
      isStatic = true;
      if (_isPunct('{')) return _staticBlock();
    }
    if (_isIdent('async') &&
        !_peekToken().isPunct('(') &&
        !_peekToken().isPunct('=') &&
        !_peekToken().newlineBefore) {
      _advance();
      isAsync = true;
    }
    if ((_isIdent('get') || _isIdent('set')) &&
        !_peekToken().isPunct('(') &&
        !_peekToken().isPunct('=') &&
        !_peekToken().isPunct(';') &&
        !_peekToken().isPunct('}')) {
      kind = switch (_advance().text) {
        'get' => MemberKind.getter,
        _ => MemberKind.setter,
      };
    }
    final starred = _eatPunct('*');
    final keyLine = _current.line;
    var computed = false;
    Expr key;
    if (_eatPunct('[')) {
      computed = true;
      key = _assignment();
      _expectPunct(']');
    } else if (_current.type == TokenType.string) {
      key = StringLit(keyLine, _advance().text);
    } else if (_current.type == TokenType.number) {
      key = StringLit(keyLine, _numberKey(_advance()));
    } else if (_isPunct('#')) {
      _advance();
      key = StringLit(keyLine, '#${_identifierName()}');
    } else {
      key = StringLit(keyLine, _identifierName());
    }
    if (_isPunct('(')) {
      final isConstructor =
          !isStatic &&
          !computed &&
          key is StringLit &&
          key.value == 'constructor';
      final function = _methodFunction(
        key is StringLit ? key.value : '',
        switch ((isConstructor, kind)) {
          (true, _) => FunctionKind.constructor,
          (_, MemberKind.getter) => FunctionKind.getter,
          (_, MemberKind.setter) => FunctionKind.setter,
          _ => FunctionKind.method,
        },
        isAsync,
        isGenerator: starred,
      );
      return ClassMember(
        key: key,
        computed: computed,
        isStatic: isStatic,
        kind: switch (isConstructor) {
          true => MemberKind.constructor,
          false => kind,
        },
        function: function,
      );
    }
    Expr? value;
    if (_eatPunct('=')) value = _assignment();
    _semicolon();
    return ClassMember(
      key: key,
      computed: computed,
      isStatic: isStatic,
      kind: MemberKind.field,
      value: value,
    );
  }

  /// `static { ... }` in a class body: code that runs once, with `this` the
  /// class.
  ClassMember _staticBlock() {
    final start = _current;
    _asyncStack.add(false);
    _generatorStack.add(false);
    final (body, _) = _functionBody(from: _position, eager: true);
    final strict = _lastBodyStrict;
    _generatorStack.removeLast();
    _asyncStack.removeLast();
    return ClassMember(
      key: StringLit(start.line, ''),
      computed: false,
      isStatic: true,
      kind: MemberKind.staticBlock,
      function: FunctionNode(
        name: '',
        params: const [],
        body: body,
        kind: FunctionKind.method,
        sourceStart: start.start,
        sourceEnd: _prevEnd,
        line: start.line,
        isStrict: strict,
      ),
    );
  }

  FunctionNode _methodFunction(
    String name,
    FunctionKind kind,
    bool isAsync, {
    bool isGenerator = false,
  }) {
    final start = _current;
    _asyncStack.add(isAsync);
    _generatorStack.add(isGenerator);
    final paramsFrom = _position;
    final params = _parameters();
    final (body, lazy) = _functionBody(from: paramsFrom, params: params);
    _generatorStack.removeLast();
    _asyncStack.removeLast();
    return FunctionNode(
      name: name,
      params: params,
      body: body,
      kind: kind,
      isAsync: isAsync,
      isGenerator: isGenerator,
      sourceStart: start.start,
      sourceEnd: _prevEnd,
      line: start.line,
      isStrict: _lastBodyStrict,
    )..lazy = lazy;
  }

  // ───────────── expressions ─────────────

  Expr _expression() {
    final line = _current.line;
    final first = _assignment();
    if (!_isPunct(',')) return first;
    final expressions = [first];
    while (_eatPunct(',')) {
      expressions.add(_assignment());
    }
    return Sequence(line, expressions);
  }

  Expr _assignment() {
    final line = _current.line;
    if (_current.type == TokenType.identifier &&
        _current.text == 'yield' &&
        _generatorStack.last) {
      return _yield();
    }
    final arrow = _tryArrow();
    if (arrow != null) return arrow;
    final left = _conditional();
    final token = _current;
    if (token.type != TokenType.punctuator ||
        !_assignmentOperators.contains(token.text)) {
      return left;
    }
    _advance();
    final right = _assignment();
    if (token.text == '=') {
      return Assign(line, '=', _toPattern(left), right);
    }
    final valid = left is Ident || left is Member || left is Index;
    if (!valid) throw JsSyntaxError('Invalid assignment target', line);
    return Assign(line, token.text, left, right);
  }

  Expr _yield() {
    final line = _advance().line;
    var delegate = false;
    if (!_current.newlineBefore && _isPunct('*')) {
      _advance();
      delegate = true;
    }
    final next = _current;
    final ends =
        _atEnd ||
        (next.newlineBefore && !delegate) ||
        (next.type == TokenType.punctuator &&
            const {')', ']', '}', ',', ';', ':'}.contains(next.text));
    Expr? argument;
    if (!ends) argument = _assignment();
    return Yield(
      line,
      argument,
      delegate: delegate,
      isAsync: _asyncStack.last,
    );
  }

  Expr? _tryArrow() {
    final token = _current;
    var isAsync = false;
    var offset = 0;
    if (token.type == TokenType.identifier &&
        token.text == 'async' &&
        !_peekToken().newlineBefore) {
      final next = _peekToken();
      final startsArrow =
          (next.type == TokenType.identifier && _peekToken(2).isPunct('=>')) ||
          (next.isPunct('(') && _parenFollowedByArrow(1));
      if (startsArrow) {
        isAsync = true;
        offset = 1;
      }
    }
    final head = _peekToken(offset);
    final isSingle =
        head.type == TokenType.identifier &&
        _peekToken(offset + 1).isPunct('=>');
    final isParen = head.isPunct('(') && _parenFollowedByArrow(offset);
    if (!isSingle && !isParen) return null;
    final start = token;
    final startPosition = _position;
    if (isAsync) _advance();
    final line = _current.line;
    final paramsFrom = _position;
    List<Pattern> params;
    if (isSingle) {
      params = [PatIdent(line, _advance().text)];
    } else {
      params = _parameters();
    }
    _expectPunct('=>');
    _asyncStack.add(isAsync);
    _generatorStack.add(false);
    FunctionNode function;
    if (_isPunct('{')) {
      final (body, lazy) = _functionBody(
        from: paramsFrom,
        params: params,
        eager: _isLikelyIife(startPosition),
      );
      function = FunctionNode(
        name: '',
        params: params,
        body: body,
        kind: FunctionKind.arrow,
        isAsync: isAsync,
        sourceStart: start.start,
        sourceEnd: _prevEnd,
        line: line,
        isStrict: _lastBodyStrict,
      )..lazy = lazy;
    } else {
      final savedNoIn = _noIn;
      final expression = _assignment();
      _noIn = savedNoIn;
      function = FunctionNode(
        name: '',
        params: params,
        body: const [],
        kind: FunctionKind.arrow,
        isAsync: isAsync,
        expressionBody: expression,
        sourceStart: start.start,
        sourceEnd: _prevEnd,
        line: line,
        isStrict: _strict,
      );
    }
    _generatorStack.removeLast();
    _asyncStack.removeLast();
    return FunctionExpr(line, function);
  }

  /// Whether the `(` at [offset] opens an arrow function's parameters.
  bool _parenFollowedByArrow(int offset) {
    // Most parenthesized expressions cannot be a parameter list from their
    // first tokens, which spares scanning to the matching paren.
    final first = _peekToken(offset + 1);
    final startsParams = switch (first.type) {
      TokenType.identifier => switch (_peekToken(offset + 2)) {
        final next =>
          next.isPunct(',') || next.isPunct(')') || next.isPunct('='),
      },
      TokenType.punctuator =>
        first.isPunct(')') ||
            first.isPunct('[') ||
            first.isPunct('{') ||
            first.isPunct('...'),
      _ => false,
    };
    if (!startsParams) return false;
    var depth = 0;
    var index = _position + offset;
    while (true) {
      final token = _tokenAt(index);
      if (token.type == TokenType.eof) return false;
      if (token.type == TokenType.punctuator) {
        final text = token.text;
        if (identical(text, '(') ||
            identical(text, '[') ||
            identical(text, '{')) {
          depth++;
        } else if (identical(text, ')') ||
            identical(text, ']') ||
            identical(text, '}')) {
          depth--;
          if (depth == 0) return _tokenAt(index + 1).isPunct('=>');
        }
      }
      index++;
    }
  }

  Expr _conditional() {
    final line = _current.line;
    final test = _binary(0);
    if (!_isPunct('?')) return test;
    _advance();
    final savedNoIn = _noIn;
    _noIn = false;
    final consequent = _assignment();
    _noIn = savedNoIn;
    _expectPunct(':');
    final alternate = _assignment();
    return Conditional(line, test, consequent, alternate);
  }

  int _precedenceOfCurrent() {
    final token = _current;
    if (token.type == TokenType.punctuator) {
      return _binaryPrecedence[token.text] ?? -1;
    }
    if (token.type == TokenType.keyword) {
      if (token.text == 'instanceof') return 8;
      if (token.text == 'in' && !_noIn) return 8;
    }
    return -1;
  }

  Expr _binary(int minimum) {
    var left = _unary();
    while (true) {
      final precedence = _precedenceOfCurrent();
      if (precedence < 0 || precedence < minimum) return left;
      final operator = _current.text;
      final line = _current.line;
      _advance();
      final rightMinimum = switch (operator) {
        '**' => precedence,
        _ => precedence + 1,
      };
      final right = _binary(rightMinimum);
      left = switch (operator) {
        '&&' || '||' || '??' => Logical(line, operator, left, right),
        _ => Binary(line, operator, left, right),
      };
    }
  }

  Expr _unary() {
    final token = _current;
    final line = token.line;
    if (token.type == TokenType.punctuator) {
      switch (token.text) {
        case '!' || '-' || '+' || '~':
          _advance();
          return Unary(line, token.text, _unary());
        case '++' || '--':
          _advance();
          return Update(line, token.text, true, _unary());
      }
    }
    if (token.type == TokenType.keyword) {
      switch (token.text) {
        case 'typeof' || 'void' || 'delete':
          _advance();
          return Unary(line, token.text, _unary());
      }
    }
    if (token.type == TokenType.identifier &&
        token.text == 'await' &&
        _asyncStack.last) {
      _advance();
      if (_asyncStack.length == _asyncBase) _module?.usesAwait = true;
      return Await(line, _unary());
    }
    return _postfix();
  }

  Expr _postfix() {
    final expression = _leftHandSide();
    final token = _current;
    final isUpdate =
        token.type == TokenType.punctuator &&
        (token.text == '++' || token.text == '--') &&
        !token.newlineBefore;
    if (!isUpdate) return expression;
    _advance();
    return Update(token.line, token.text, false, expression);
  }

  Expr _leftHandSide() {
    var expression = switch (_isKeyword('new')) {
      true => _newExpression(),
      false => _primary(),
    };
    while (true) {
      final token = _current;
      final line = token.line;
      if (token.isPunct('.')) {
        _advance();
        var name = '';
        if (_isPunct('#')) {
          _advance();
          name = '#${_identifierName()}';
        } else {
          name = _identifierName();
        }
        expression = Member(line, expression, name);
        continue;
      }
      if (token.isPunct('?.')) {
        _advance();
        if (_isPunct('(')) {
          expression = Call(line, expression, _arguments(), optional: true);
          continue;
        }
        if (_eatPunct('[')) {
          final index = _expressionAllowingIn();
          _expectPunct(']');
          expression = Index(line, expression, index, optional: true);
          continue;
        }
        expression = Member(
          line,
          expression,
          _identifierName(),
          optional: true,
        );
        continue;
      }
      if (token.isPunct('[')) {
        _advance();
        final index = _expressionAllowingIn();
        _expectPunct(']');
        expression = Index(line, expression, index);
        continue;
      }
      if (token.isPunct('(')) {
        expression = Call(
          line,
          expression,
          _arguments(immediate: expression is FunctionExpr),
        );
        continue;
      }
      if (token.type == TokenType.template) {
        _advance();
        final parts = token.template;
        if (parts == null) return expression;
        expression = TaggedTemplate(
          line,
          expression,
          parts.strings,
          parts.raws,
          [for (final tokens in parts.expressions) _subExpression(tokens)],
        );
        continue;
      }
      return expression;
    }
  }

  Expr _expressionAllowingIn() {
    final saved = _noIn;
    _noIn = false;
    final expression = _expression();
    _noIn = saved;
    return expression;
  }

  Expr _newExpression() {
    final line = _advance().line;
    if (_isPunct('.')) {
      _advance();
      if (_identifierName() != 'target') _fail("Expected 'target'");
      return NewTargetExpr(line);
    }
    Expr callee;
    if (_isKeyword('new')) {
      callee = _newExpression();
    } else {
      callee = _primary();
    }
    while (true) {
      final token = _current;
      if (token.isPunct('.')) {
        _advance();
        callee = Member(token.line, callee, _identifierName());
        continue;
      }
      if (token.isPunct('[')) {
        _advance();
        final index = _expressionAllowingIn();
        _expectPunct(']');
        callee = Index(token.line, callee, index);
        continue;
      }
      break;
    }
    final arguments = switch (_isPunct('(')) {
      true => _arguments(),
      false => <Expr>[],
    };
    return New(line, callee, arguments);
  }

  /// Where the arguments of a call to a function expression start. Such a
  /// call is a wrapper like `(function (root, factory) {...})(this, function
  /// () {...})`, whose function arguments run at once.
  final List<int> _immediateArgumentStarts = [];

  List<Expr> _arguments({bool immediate = false}) {
    _expectPunct('(');
    final saved = _noIn;
    _noIn = false;
    final arguments = <Expr>[];
    while (!_isPunct(')')) {
      final line = _current.line;
      if (immediate) _immediateArgumentStarts.add(_position);
      if (_eatPunct('...')) {
        arguments.add(SpreadElement(line, _assignment()));
      } else {
        arguments.add(_assignment());
      }
      if (!_isPunct(')')) _expectPunct(',');
    }
    _advance();
    _noIn = saved;
    return arguments;
  }

  Expr _subExpression(List<Token> tokens) {
    final parser = Parser._tokens(_source, tokens)
      .._strict = _strict
      .._asyncStack.add(_asyncStack.last)
      .._generatorStack.add(_generatorStack.last)
      .._module = _module
      .._asyncBase = switch (_asyncStack.length == _asyncBase) {
        true => 2,
        false => 3,
      };
    final expression = parser._expression();
    if (!parser._atEnd) parser._fail('Unexpected token in template expression');
    return expression;
  }

  Expr _primary() {
    final token = _current;
    final line = token.line;
    // `#name in object`: private names are stored as `#name` properties.
    if (token.type == TokenType.punctuator && token.text == '#') {
      _advance();
      return StringLit(line, '#${_identifierName()}');
    }
    switch (token.type) {
      case TokenType.number:
        _advance();
        return NumberLit(line, token.number);
      case TokenType.bigint:
        _advance();
        return BigIntLit(line, token.bigInt ?? BigInt.zero);
      case TokenType.string:
        _advance();
        return StringLit(line, token.text);
      case TokenType.template:
        _advance();
        final parts = token.template;
        if (parts == null) return StringLit(line, '');
        return TemplateLit(
          line,
          parts.strings,
          [for (final tokens in parts.expressions) _subExpression(tokens)],
        );
      case TokenType.regex:
        _advance();
        return RegexLit(line, token.text, token.flags);
      case TokenType.identifier:
        if (token.text == 'async' &&
            _peekToken().isKeyword('function') &&
            !_peekToken().newlineBefore) {
          _advance();
          return FunctionExpr(line, _functionNode(isAsync: true));
        }
        _advance();
        return Ident(line, token.text);
      case TokenType.keyword:
        switch (token.text) {
          case 'this':
            _advance();
            return ThisExpr(line);
          case 'null':
            _advance();
            return NullLit(line);
          case 'true' || 'false':
            _advance();
            return BoolLit(line, token.text == 'true');
          case 'function':
            return FunctionExpr(line, _functionNode());
          case 'class':
            return ClassExpr(line, _classNode());
          case 'super':
            _advance();
            return SuperExpr(line);
          case 'import':
            _advance();
            if (_isPunct('(')) {
              return Call(line, Ident(line, '*dynamicImport'), _arguments());
            }
            if (_eatPunct('.')) {
              if (_identifierName() != 'meta') _fail("Expected 'meta'");
              return Ident(line, '*meta');
            }
            _fail("Unexpected token 'import'");
        }
      case TokenType.punctuator:
        switch (token.text) {
          case '(':
            _advance();
            final saved = _noIn;
            _noIn = false;
            final expression = _expression();
            _noIn = saved;
            _expectPunct(')');
            return expression;
          case '[':
            return _arrayLiteral();
          case '{':
            return _objectLiteral();
        }
      case TokenType.eof:
        break;
    }
    throw JsSyntaxError(
      "Unexpected token '${_describe(token)}'",
      line,
      offset: token.start,
    );
  }

  Expr _arrayLiteral() {
    final line = _advance().line;
    final saved = _noIn;
    _noIn = false;
    final elements = <Expr?>[];
    while (!_isPunct(']')) {
      if (_isPunct(',')) {
        _advance();
        elements.add(null);
        continue;
      }
      final elementLine = _current.line;
      if (_eatPunct('...')) {
        elements.add(SpreadElement(elementLine, _assignment()));
      } else {
        elements.add(_assignment());
      }
      if (!_isPunct(']')) _expectPunct(',');
    }
    _advance();
    _noIn = saved;
    return ArrayLit(line, elements);
  }

  Expr _objectLiteral() {
    final line = _advance().line;
    final saved = _noIn;
    _noIn = false;
    final properties = <ObjectProperty>[];
    while (!_isPunct('}')) {
      properties.add(_objectProperty());
      if (!_isPunct('}')) _expectPunct(',');
    }
    _advance();
    _noIn = saved;
    return ObjectLit(line, properties);
  }

  ObjectProperty _objectProperty() {
    final keyLine = _current.line;
    if (_eatPunct('...')) {
      final argument = _assignment();
      return ObjectProperty(
        key: StringLit(keyLine, ''),
        value: argument,
        spread: true,
      );
    }
    var isAsync = false;
    var accessor = PropertyKind.init;
    if (_isIdent('async') && _startsMethodKey(_peekToken())) {
      _advance();
      isAsync = true;
    }
    if ((_isIdent('get') || _isIdent('set')) &&
        _startsMethodKey(_peekToken())) {
      accessor = switch (_advance().text) {
        'get' => PropertyKind.getter,
        _ => PropertyKind.setter,
      };
    }
    final starred = _eatPunct('*');
    var computed = false;
    Expr key;
    String keyName = '';
    if (_eatPunct('[')) {
      computed = true;
      key = _assignment();
      _expectPunct(']');
    } else if (_current.type == TokenType.string) {
      keyName = _advance().text;
      key = StringLit(keyLine, keyName);
    } else if (_current.type == TokenType.number) {
      keyName = _numberKey(_advance());
      key = StringLit(keyLine, keyName);
    } else {
      final identifier = _current;
      keyName = _identifierName();
      key = StringLit(keyLine, keyName);
      final isShorthand =
          !_isPunct(':') &&
          !_isPunct('(') &&
          accessor == PropertyKind.init &&
          !isAsync;
      if (isShorthand) {
        if (identifier.type != TokenType.identifier) {
          throw JsSyntaxError(
            'Unexpected keyword in shorthand property',
            keyLine,
          );
        }
        Expr value = Ident(keyLine, keyName);
        if (_isPunct('=')) {
          _advance();
          value = Assign(
            keyLine,
            '=',
            PatIdent(keyLine, keyName),
            _assignment(),
          );
        }
        return ObjectProperty(key: key, value: value, shorthand: true);
      }
    }
    if (_isPunct('(')) {
      final kind = switch (accessor) {
        PropertyKind.getter => FunctionKind.getter,
        PropertyKind.setter => FunctionKind.setter,
        PropertyKind.init => FunctionKind.method,
      };
      final function = _methodFunction(
        keyName,
        kind,
        isAsync,
        isGenerator: starred,
      );
      return ObjectProperty(
        key: key,
        value: FunctionExpr(keyLine, function),
        computed: computed,
        kind: accessor,
      );
    }
    _expectPunct(':');
    return ObjectProperty(key: key, value: _assignment(), computed: computed);
  }

  bool _startsMethodKey(Token next) {
    if (next.isPunct(',') ||
        next.isPunct(':') ||
        next.isPunct('(') ||
        next.isPunct('}') ||
        next.isPunct('=')) {
      return false;
    }
    return true;
  }
}

/// What a module collects while it is parsed.
final class _ModuleBuilder {
  final List<String> requests = [];
  final List<ImportAlias> aliases = [];
  final List<(String, String)> exports = [];
  final List<ReExport> reExports = [];
  final List<Stmt> hostDeclarations = [];
  var hosts = 0;
  var usesAwait = false;

  void request(String specifier) {
    if (!requests.contains(specifier)) requests.add(specifier);
  }
}
