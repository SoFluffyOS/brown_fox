// A small React-like renderer: elements, fibers linked by child, sibling and
// return, a work loop with a switch on the tag, hooks in arrays, props
// diffed with for-in, effects as closures and markup built as a string.
var HOST = 5, TEXT = 6, FUNC = 0;
function h(type, props) {
  var children = [];
  for (var i = 2; i < arguments.length; i++) {
    var child = arguments[i];
    if (Array.isArray(child)) { for (var j = 0; j < child.length; j++) children.push(child[j]); }
    else children.push(child);
  }
  return {type: type, props: props || {}, children: children, key: props && props.key != null ? props.key : null};
}
function Fiber(tag, type, props, key) {
  this.tag = tag; this.type = type; this.props = props; this.key = key;
  this.child = null; this.sibling = null; this.return = null; this.alternate = null;
  this.hooks = null; this.flags = 0; this.text = null; this.dom = null;
}
var current = null, hookIndex = 0, effects = [];
function useState(initial) {
  var hooks = current.hooks || (current.hooks = []);
  var i = hookIndex++;
  if (hooks.length <= i) hooks.push({value: typeof initial === 'function' ? initial() : initial});
  var hook = hooks[i];
  return [hook.value, function (v) { hook.value = v; }];
}
function useEffect(fn) { effects.push(fn); }
function childrenOf(element) {
  if (typeof element === 'string' || typeof element === 'number') return [];
  return element.children;
}
function fiberFor(element) {
  if (typeof element === 'string' || typeof element === 'number') {
    var t = new Fiber(TEXT, null, null, null); t.text = '' + element; return t;
  }
  var tag = typeof element.type === 'function' ? FUNC : HOST;
  return new Fiber(tag, element.type, element.props, element.key);
}
function reconcile(parent, elements) {
  var previous = null;
  for (var i = 0; i < elements.length; i++) {
    if (elements[i] == null || elements[i] === false) continue;
    var fiber = fiberFor(elements[i]);
    fiber.return = parent;
    fiber.elements = childrenOf(elements[i]);
    if (previous === null) parent.child = fiber; else previous.sibling = fiber;
    previous = fiber;
  }
}
function beginWork(fiber) {
  switch (fiber.tag) {
    case FUNC:
      current = fiber; hookIndex = 0;
      var props = fiber.props;
      var rendered = fiber.type(props);
      reconcile(fiber, [rendered]);
      break;
    case HOST:
      var attrs = '';
      for (var name in fiber.props) {
        if (name === 'key' || name === 'children') continue;
        var value = fiber.props[name];
        if (value == null || typeof value === 'function') continue;
        attrs += ' ' + (name === 'className' ? 'class' : name) + '="' + value + '"';
      }
      fiber.dom = '<' + fiber.type + attrs + '>';
      reconcile(fiber, fiber.elements);
      break;
    case TEXT:
      fiber.dom = fiber.text;
      break;
  }
}
function completeWork(fiber, out) {
  if (fiber.tag === HOST) out.push('</' + fiber.type + '>');
}
function render(element) {
  var root = new Fiber(HOST, 'root', {}, null);
  root.elements = [element];
  reconcile(root, root.elements);
  var out = [], fiber = root.child;
  while (fiber !== null) {
    beginWork(fiber);
    if (fiber.dom !== null) out.push(fiber.dom);
    if (fiber.child !== null) { fiber = fiber.child; continue; }
    while (fiber !== null) {
      completeWork(fiber, out);
      if (fiber.sibling !== null) { fiber = fiber.sibling; break; }
      fiber = fiber.return;
      if (fiber === root) { fiber = null; }
    }
  }
  for (var e = 0; e < effects.length; e++) effects[e]();
  effects.length = 0;
  return out.join('');
}
function Item(props) {
  var state = useState(function () { return props.n * 2; });
  useEffect(function () { state[1](state[0] + 1); });
  return h('li', {className: props.n % 2 ? 'odd' : 'even', 'data-n': props.n, onClick: function () {}},
    h('span', null, 'Item ', props.n), ' = ', state[0]);
}
function List(props) {
  var items = [];
  for (var i = 0; i < props.count; i++) items.push(h(Item, {key: i, n: i}));
  return h('ul', {id: 'list'}, h('li', null, 'head'), h('div', {className: 'items'}, items[0]), items.length > 1 ? h('section', null) : null);
}
function App(props) {
  var rows = [];
  for (var r = 0; r < props.rows; r++) rows.push(h(List, {key: r, count: 1}));
  var nested = [];
  for (var i = 0; i < props.items; i++) nested.push(h(Item, {key: 'k' + i, n: i}));
  return h('div', {className: 'app'}, h('nav', null, rows), h('main', null, nested));
}
var total = 0, html = '';
for (var pass = 0; pass < PASSES; pass++) { html = render(h(App, {rows: 40, items: 300})); total += html.length; }
result = total + ':' + html.length;
