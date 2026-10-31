import 'package:fluffy_core/fluffy_core.dart';
import 'package:fluffy_render/fluffy_render.dart';
import 'package:fluffy_render/testing/testing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  FormSubmission collect(String html, {String? submitter}) {
    final doc = layoutHtml(html);
    return FormSubmission.collect(
      doc.arena,
      doc.byId('f'),
      submitter: switch (submitter) {
        final id? => doc.byId(id),
        null => DocumentArena.noNode,
      },
    );
  }

  test('the live value, checkedness and selectedness are submitted', () {
    final doc = layoutHtml(
      '<form id="f"><input id="q" name="q" value="default">'
      '<input id="c" type="checkbox" name="c" checked>'
      '<select name="s"><option id="o1">one</option><option selected>two</option></select>'
      '<textarea id="t" name="t">text</textarea></form>',
    );
    final controls = doc.arena.controls;
    controls
      ..setValue(doc.byId('q'), 'typed')
      ..setChecked(doc.byId('c'), false)
      ..setValue(doc.byId('t'), 'edited');
    for (final option in doc.arena.descendants(doc.byId('f'))) {
      if (doc.arena.tagAtom[option] != Atoms.option) continue;
      controls.setSelected(option, option == doc.byId('o1'));
    }
    final form = FormSubmission.collect(doc.arena, doc.byId('f'));
    expect(form.fields, [('q', 'typed'), ('s', 'one'), ('t', 'edited')]);
  });

  test('text, checked boxes, selects and textareas are collected in order', () {
    final form = collect(
      '<form id="f" action="/go" method="POST">'
      '<input name="q" value="a b&c">'
      '<input type="hidden" name="h" value="1">'
      '<input type="checkbox" name="on" checked>'
      '<input type="checkbox" name="off">'
      '<input type="radio" name="r" value="x"><input type="radio" name="r" value="y" checked>'
      '<select name="s"><option value="1">one</option><option selected>two</option></select>'
      '<select name="d"><option>first</option><option>second</option></select>'
      '<textarea name="t">hello</textarea>'
      '<input name="skip" value="no" disabled><input value="unnamed">'
      '<input type="submit" name="go" value="Go"></form>',
    );
    expect(form.action, '/go');
    expect(form.isPost, isTrue);
    expect(form.fields, [
      ('q', 'a b&c'),
      ('h', '1'),
      ('on', 'on'),
      ('r', 'y'),
      ('s', 'two'),
      ('d', 'first'),
      ('t', 'hello'),
    ]);
    expect(
      form.urlEncoded,
      'q=a+b%26c&h=1&on=on&r=y&s=two&d=first&t=hello',
    );
  });

  test('the submitter adds its own pair and may override action and method', () {
    final form = collect(
      '<form id="f" action="/a">'
      '<input name="q" value="x">'
      '<button id="b" name="act" value="save" formaction="/b" formmethod="post">'
      'Save</button><button name="other" value="z">z</button></form>',
      submitter: 'b',
    );
    expect(form.action, '/b');
    expect(form.method, 'post');
    expect(form.fields, [('q', 'x'), ('act', 'save')]);
  });

  test('a form with no method or action is a GET to the same page', () {
    final form = collect('<form id="f"><input name="q" value="1"></form>');
    expect(form.method, 'get');
    expect(form.action, '');
    expect(form.isPost, isFalse);
  });

  test('a form-associated custom element submits the value it was given, '
      'under its name, unless it is disabled', () {
    final doc = layoutHtml(
      '<form id="f"><input name="a" value="1">'
      '<x-face id="one" name="one"></x-face>'
      '<x-face id="pairs" name="ignored"></x-face>'
      '<x-face id="off" name="off" disabled></x-face>'
      '<x-face id="none" name="none"></x-face>'
      '<fieldset disabled><x-face id="boxed" name="boxed"></x-face></fieldset>'
      '<input name="z" value="2"></form>',
    );
    final internals = doc.arena.internals;
    for (final id in const ['one', 'pairs', 'off', 'none', 'boxed']) {
      internals.markFormAssociated(doc.byId(id));
    }
    internals
      ..setFormValue(doc.byId('one'), 'x y')
      ..setFormValue(doc.byId('pairs'), [('k', 'v1'), ('k', 'v2')])
      ..setFormValue(doc.byId('off'), 'no')
      ..setFormValue(doc.byId('boxed'), 'no');
    final form = FormSubmission.collect(doc.arena, doc.byId('f'));
    expect(form.fields, [
      ('a', '1'),
      ('one', 'x y'),
      ('k', 'v1'),
      ('k', 'v2'),
      ('z', '2'),
    ]);
  });
}
