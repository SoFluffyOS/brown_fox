// Reads the line and box geometry of a probe page: the bounding box of every
// element with an id, its client rects when it has several, and the rects of
// every text node under an element marked data-t, line by line. Chrome and
// the engine run the same reader and their answers are compared.
(function () {
  function round(value) { return Math.round(value * 1000) / 1000; }
  function rect(r) { return [round(r.left), round(r.top), round(r.width), round(r.height)]; }
  function list(rects) {
    var out = [];
    for (var i = 0; i < rects.length; i++) out.push(rect(rects[i]));
    return out;
  }
  function texts(node, owner, counts, out) {
    for (var child = node.firstChild; child; child = child.nextSibling) {
      if (child.nodeType === 3) {
        if (!/\S/.test(child.data)) continue;
        counts[owner] = (counts[owner] || 0) + 1;
        var range = document.createRange();
        range.selectNodeContents(child);
        out[owner + '~' + counts[owner]] = list(range.getClientRects());
      } else if (child.nodeType === 1) {
        texts(child, child.id || owner, counts, out);
      }
    }
  }
  window.__lineProbe = function () {
    var out = {};
    var elements = document.body.querySelectorAll('[id]');
    for (var i = 0; i < elements.length; i++) {
      var element = elements[i];
      out[element.id] = [rect(element.getBoundingClientRect())];
      var rects = element.getClientRects();
      if (rects.length > 1) out[element.id + '@'] = list(rects);
    }
    var hosts = document.body.querySelectorAll('[data-t]');
    var counts = {};
    for (var j = 0; j < hosts.length; j++) texts(hosts[j], hosts[j].id, counts, out);
    return JSON.stringify(out);
  };
})();
