// The border box of every rendered element of the page, in document order,
// as JSON: [key, left, top, width, height] in document coordinates. The key
// is the element's path from the root, a step per element as its tag and its
// place among the siblings of that tag, restarted at an element with a
// unique id, so the same element has the same key in both browsers when
// their trees agree. Runs in Chrome over the DevTools protocol and in the
// engine through tool/geometry_test.dart.
(function () {
  var skip = { script: 1, style: 1, noscript: 1, template: 1, head: 1 };
  var seen = {};
  var all = document.querySelectorAll('[id]');
  for (var i = 0; i < all.length; i++) seen[all[i].id] = (seen[all[i].id] || 0) + 1;
  var sx = window.scrollX, sy = window.scrollY;
  var out = [];
  function round(value) { return Math.round(value * 100) / 100; }
  // What a closed <details> holds besides its summary is not shown: Chrome
  // still lays it out, hidden, where the engine makes no box.
  function walk(parent, path) {
    var closed = parent.localName === 'details' && !parent.open;
    var counts = {};
    for (var child = parent.firstElementChild; child; child = child.nextElementSibling) {
      var tag = child.localName;
      counts[tag] = (counts[tag] || 0) + 1;
      if (skip[tag]) continue;
      if (closed && tag !== 'summary') continue;
      var key = child.id && seen[child.id] === 1
        ? '#' + child.id
        : path + '/' + tag + (counts[tag] > 1 ? '[' + counts[tag] + ']' : '');
      if (child.getClientRects().length > 0) {
        var box = child.getBoundingClientRect();
        out.push([key, round(box.left + sx), round(box.top + sy), round(box.width), round(box.height)]);
      }
      walk(child, key);
    }
  }
  walk(document.documentElement, 'html');
  return JSON.stringify({
    width: window.innerWidth,
    height: document.documentElement.scrollHeight,
    scroll: [sx, sy],
    elements: out,
  });
})()
