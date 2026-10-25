// Application-style code: classes with getters and methods, closures over
// state, array building and indexing, Map lookups and string building.
class Todo {
  constructor(id, title, tags) { this.id = id; this.title = title; this.tags = tags; this.done = id % 3 === 0; this.created = id * 1000; }
  get label() { return '#' + this.id + ' ' + this.title; }
  matches(query) { return this.title.indexOf(query) >= 0 || this.tags.some(function (t) { return t === query; }); }
}
class Store {
  constructor() { this.items = []; this.byTag = new Map(); this.listeners = []; }
  add(todo) {
    this.items.push(todo);
    for (var i = 0; i < todo.tags.length; i++) {
      var tag = todo.tags[i];
      var list = this.byTag.get(tag);
      if (list === undefined) { list = []; this.byTag.set(tag, list); }
      list.push(todo.id);
    }
    this.emit('add', todo);
  }
  on(fn) { this.listeners.push(fn); }
  emit(kind, payload) { for (var i = 0; i < this.listeners.length; i++) this.listeners[i](kind, payload); }
  get open() { return this.items.filter(function (t) { return !t.done; }); }
}
function makeCounter() { var counts = {}; return function (kind) { counts[kind] = (counts[kind] || 0) + 1; return counts[kind]; }; }
var words = ['alpha', 'beta', 'gamma', 'delta', 'omega', 'sigma'];
var checksum = 0, out = '';
for (var pass = 0; pass < PASSES; pass++) {
  var store = new Store(), count = makeCounter(), seen = 0;
  store.on(function (kind) { seen += count(kind); });
  for (var i = 0; i < 600; i++) {
    store.add(new Todo(i, words[i % 6] + ' task ' + i, [words[i % 6], words[(i * 7) % 6]]));
  }
  var open = store.open, html = [];
  for (var j = 0; j < open.length; j++) {
    var t = open[j];
    if (t.matches('gamma') || t.matches('omega')) html.push(`<li data-id="${t.id}">${t.label}</li>`);
  }
  var grid = [];
  for (var r = 0; r < 60; r++) { var row = []; for (var c = 0; c < 60; c++) row.push((r * c) & 15); grid.push(row); }
  var sum = 0;
  for (var r2 = 0; r2 < 60; r2++) for (var c2 = 0; c2 < 60; c2++) sum += grid[r2][c2] * (grid[c2][r2] + 1);
  var sorted = open.slice().sort(function (a, b) { return b.created - a.created; }).map(function (t) { return t.id; });
  out = html.join('');
  checksum += out.length + sum + sorted[0] + seen + store.byTag.get('beta').length;
}
result = checksum + ':' + out.length;
