/// A script engine that can stop a long task between event-loop turns and
/// carry on with it later, so frames and input are not held behind it.
///
/// While [isBusy] the page is in the middle of a task: what the host would
/// run on it (the parser's next nodes, events, a new layout of the tree)
/// waits, so the task sees nothing change under it, and the host keeps
/// showing and scrolling what it drew before the task began.
abstract interface class TaskHost {
  /// Whether a task was stopped and has not finished.
  bool get isBusy;

  /// Runs [action] once the stopped task is done, or now when none is.
  void whenIdle(void Function() action);
}
