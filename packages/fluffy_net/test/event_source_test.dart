import 'package:fluffy_js/fluffy_js.dart';
import 'package:fluffy_js/testing/dom_harness.dart';
import 'package:fluffy_net/fluffy_net.dart';
import 'package:test/test.dart';

FetchResponse stream(String body, {String type = 'text/event-stream'}) =>
    FetchResponse(
      status: 200,
      statusText: 'OK',
      body: body,
      headers: {'content-type': type},
    );

/// Runs [source] against a server that answers each request with the next of
/// [responses] (the last one repeats) and records the request headers.
Future<(String, List<Map<String, String>>)> run(
  String source,
  List<FetchResponse> responses, {
  int steps = 30,
  double step = 1,
}) async {
  final dom = DomHarness(
    '<html><body></body></html>',
    baseUrl: 'https://site.test/app/',
    extensions: const [NetExtension()],
  );
  final seen = <Map<String, String>>[];
  dom.runtime.window.fetchHandler = (url, method, body, headers) async {
    seen.add({'url': url, ...headers});
    final index = seen.length - 1;
    return responses[index < responses.length ? index : responses.length - 1];
  };
  dom.run('globalThis.log = [];\n$source');
  for (var round = 0; round < steps; round++) {
    await Future<void>.delayed(Duration.zero);
    dom.advance(step);
  }
  return (dom.show("result = log.join('|')"), seen);
}

void main() {
  test('events, named events, ids and multi-line data are delivered', () async {
    final (log, seen) = await run(
      '''
        const es = new EventSource('/events');
        log.push(es.readyState, es.url, EventSource.CONNECTING, EventSource.OPEN, EventSource.CLOSED);
        es.onopen = () => log.push('open ' + es.readyState);
        es.onmessage = (e) => log.push('msg ' + e.data.replace('\\n', '/') + ' id=' + e.lastEventId + ' ' + e.origin + ' ' + (e instanceof MessageEvent));
        es.addEventListener('tick', (e) => log.push('tick ' + e.data));
        es.onerror = () => { log.push('error ' + es.readyState); es.close(); log.push('closed ' + es.readyState); };
      ''',
      [
        stream(
          ': comment\n'
          'data: one\n\n'
          'id: 7\n'
          'data: two\n'
          'data: lines\n\n'
          'event: tick\n'
          'data: t\n\n'
          'data\n\n'
          'retry: 50\n'
          'data:nospace\n\n',
        ),
      ],
    );
    expect(
      log,
      "'0|https://site.test/events|0|1|2|open 1|"
      'msg one id= https://site.test true|'
      'msg two/lines id=7 https://site.test true|'
      'tick t|'
      'msg  id=7 https://site.test true|'
      'msg nospace id=7 https://site.test true|'
      "error 0|closed 2'",
    );
    expect(seen.single['accept'], 'text/event-stream');
  });

  test('a wrong content type fails the connection for good', () async {
    final (log, seen) = await run(
      '''
        const es = new EventSource('/nope');
        es.onerror = () => log.push('error ' + es.readyState);
        es.onopen = () => log.push('unexpected open');
      ''',
      [stream('data: x\n\n', type: 'text/plain')],
      steps: 200,
      step: 100,
    );
    expect(log, "'error 2'");
    expect(seen, hasLength(1));
  });

  test('close stops delivery and reconnects', () async {
    final (log, seen) = await run(
      '''
        const es = new EventSource('/s');
        es.onmessage = (e) => { log.push(e.data); es.close(); };
      ''',
      [stream('data: a\n\ndata: b\n\n')],
      steps: 100,
      step: 100,
    );
    expect(log, "'a'");
    expect(seen, hasLength(1));
  });

  test('a stream that ends reconnects with Last-Event-ID', () async {
    final (log, seen) = await run(
      '''
        const es = new EventSource('/s');
        es.onmessage = (e) => log.push(e.data + '@' + e.lastEventId);
        es.onerror = () => log.push('dropped ' + es.readyState);
        es.onopen = () => log.push('open');
        setTimeout(() => es.close(), 400);
      ''',
      [
        stream('retry: 100\nid: 5\ndata: first\n\n'),
        stream('id: 6\ndata: second\n\n'),
      ],
      steps: 60,
      step: 10,
    );
    expect(
      log,
      "'open|first@5|dropped 0|open|second@6|dropped 0|open|second@6|dropped 0|open|second@6|dropped 0'",
    );
    expect(seen.first.containsKey('last-event-id'), isFalse);
    expect(seen[1]['last-event-id'], '5');
    expect(seen[2]['last-event-id'], '6');
  });

  test('the constructor needs new and a url', () async {
    final (log, _) = await run(
      '''
        try { EventSource('/x'); } catch (e) { log.push(e.name); }
        try { new EventSource(); } catch (e) { log.push(e.name); }
        log.push(new EventSource('/y') instanceof EventTarget);
      ''',
      [stream('')],
    );
    expect(log, "'TypeError|TypeError|true'");
  });
}
