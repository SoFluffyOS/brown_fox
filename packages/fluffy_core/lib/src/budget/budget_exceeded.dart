/// A page asked for more work or memory than one page may take, and that
/// work was stopped.
///
/// It is the only way an engine stage says "enough": the stage stops, the
/// host hears what ran out, and the process keeps its memory.
final class BudgetExceeded implements Exception {
  const BudgetExceeded(this.budget, this.limit);

  /// What ran out, such as `DOM nodes`.
  final String budget;

  /// The ceiling that was reached, in the budget's own unit.
  final int limit;

  /// What the host shows the user and the console.
  String get message => 'Stopped: $budget passed its limit of $limit';

  @override
  String toString() => message;
}

/// Tells the host that a budget stopped some work of the page.
typedef BudgetReporter = void Function(BudgetExceeded exceeded);
