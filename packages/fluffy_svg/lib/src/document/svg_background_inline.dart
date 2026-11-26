/// Runs [work] in place: without isolates (the web) there is nowhere else.
Future<T> runInBackground<T>(T Function() work) => Future.sync(work);
