// The sweep runner, shared by headless Chrome (the oracle) and the engine.
// Keep both sides identical: a change here needs a new chrome.json.
(function () {
  var FIXTURE = '<div id="box" class="a b" data-foo-bar="1" title="t"><span id="s1">one</span><span id="s2">two</span>text</div>' +
    '<form id="f" action="/go" method="post"><input id="i1" name="user" value="v1" required><input id="i2" type="number" name="n" value="5" min="1" max="10" step="1">' +
    '<input id="cb" type="checkbox" name="c" value="on1" checked><input id="r1" type="radio" name="r" value="x"><input id="r2" type="radio" name="r" value="y" checked>' +
    '<select id="sel" name="s"><option value="a">A</option><option value="b" selected>B</option><optgroup label="g"><option>C</option></optgroup></select>' +
    '<select id="msel" name="m" multiple><option value="1" selected>1</option><option value="2">2</option><option value="3" selected>3</option></select>' +
    '<textarea id="ta" name="t">hello</textarea><button id="btn" type="submit" name="b" value="bv">Go</button><input id="dis" name="d" disabled value="x">' +
    '<fieldset id="fs"><input id="i3" name="inner" value="iv"></fieldset><output id="out" name="o">0</output></form>' +
    '<input id="email" type="email" value="bad"><input id="pat" pattern="[a-z]+" value="ABC"><input id="txt" type="text" value="abcdef" maxlength="10">' +
    '<input id="dt" type="date" value="2024-03-05"><input id="rng" type="range" min="0" max="100" value="40"><input id="file" type="file">' +
    '<table id="tb"><caption>cap</caption><thead><tr><th>h</th></tr></thead><tbody><tr id="tr1"><td>1</td><td>2</td></tr><tr><td>3</td><td>4</td></tr></tbody></table>' +
    '<p id="p">Hello <b id="bold">bold</b> world</p><ul id="list"><li>a</li><li>b</li><li>c</li></ul>' +
    '<div id="ce" contenteditable="true">edit</div><video id="vid" src="v.mp4" muted loop></video><audio id="aud"></audio>' +
    '<a id="lnk" href="https://example.com/path?q=1#h">link</a><img id="img" alt="i" width="10" height="20"><label id="lab" for="i1">L</label>' +
    '<style id="st">.zz { color: red; } #box { margin: 1px; }</style>';
  function ser(v, depth) {
    depth = depth || 0;
    if (v === undefined) return 'undefined';
    if (v === null) return 'null';
    var t = typeof v;
    if (t === 'number') return Object.is(v, -0) ? '-0' : String(v);
    if (t === 'string') return JSON.stringify(v);
    if (t === 'boolean' || t === 'bigint') return String(v);
    if (t === 'symbol') return 'Symbol';
    if (t === 'function') return 'fn:' + (v.name || '');
    if (depth > 2) return '…';
    if (Array.isArray(v)) return '[' + v.map(function (x) { return ser(x, depth + 1); }).join(',') + ']';
    if (typeof Node !== 'undefined' && v instanceof Node) return '<' + v.nodeName + (v.id ? '#' + v.id : '') + '>';
    return Object.prototype.toString.call(v);
  }
  window.__ser = ser;
  window.__results = {};
  // Runs one check on a fresh fixture and records its serialized value, or
  // '!' and the error name, in __results[name]. Returns true when the value
  // was recorded at once; for a promise it returns false and calls onLater
  // after recording.
  function runOne(name, code, onLater) {
    // A selection an earlier check left, such as the caret Chrome puts in a
    // focused text field, would show through in the next one.
    window.getSelection().removeAllRanges();
    var sandbox = document.getElementById('sandbox');
    sandbox.innerHTML = FIXTURE;
    var value;
    try {
      value = new Function('S', '$', 'ser', code)(sandbox, function (sel) { return sandbox.querySelector(sel); }, ser);
    } catch (e) {
      window.__results[name] = '!' + (e && e.name);
      return true;
    }
    if (!(value && typeof value.then === 'function')) {
      window.__results[name] = ser(value);
      return true;
    }
    var settled = false;
    function settle(result) {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      window.__results[name] = result;
      if (onLater) onLater();
    }
    var timer = setTimeout(function () { settle('!timeout'); }, 300);
    value.then(function (v) { settle(ser(v)); }, function (e) { settle('!' + (e && e.name)); });
    return false;
  }
  window.__runOne = runOne;
  // Runs every check in order, ten per task, then writes the results into
  // #__out where --dump-dom can read them.
  window.__runAll = function (tests) {
    var index = 0;
    function next() {
      var batch = 0;
      while (index < tests.length) {
        if (batch++ >= 10) { setTimeout(next, 0); return; }
        var entry = tests[index++];
        if (!runOne(entry[0], entry[1], next)) return;
      }
      window.__done = true;
      document.getElementById('__out').textContent = JSON.stringify(window.__results);
    }
    next();
  };
})();
