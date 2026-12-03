import '../../../features/project_workspace/models/storyboard.dart';
import 'storyboard_flow.dart';

/// A TC can visit the same screen state twice. Its step number distinguishes
/// those visits without introducing additional nodes in the storyboard.
typedef ReviewPosition = ({String key, String? journey, int? step});

class StoryboardContinuation {
  const StoryboardContinuation(this.label, this.positions);
  final String label;
  final List<ReviewPosition> positions;

  factory StoryboardContinuation.from(
    Storyboard board,
    StoryState current,
    StoryboardFlow flow, {
    QaJourney? journey,
    int? step,
  }) {
    if (journey != null) {
      final index =
          step != null && journey.steps.elementAtOrNull(step) == current.key
          ? step
          : journey.steps.indexOf(current.key);
      if (index >= 0 && index + 1 < journey.steps.length) {
        return StoryboardContinuation('다음 단계', [
          (
            key: journey.steps[index + 1],
            journey: journey.name,
            step: index + 1,
          ),
        ]);
      }
      final journeys = board.plan!.journeys;
      final next = journeys.elementAtOrNull(journeys.indexOf(journey) + 1);
      if (next != null) {
        return StoryboardContinuation('다음 여정 · ${next.name}', [
          (key: next.steps.first, journey: next.name, step: 0),
        ]);
      }
      return const StoryboardContinuation('보드로 돌아가기', []);
    }

    final screens = flow.nextScreens(current.key).toSet();
    final destinations = {
      ...flow.nextStates(current.key),
      for (final state in board.states)
        if (screens.contains(state.screen)) state,
    };
    if (destinations.isNotEmpty) {
      return StoryboardContinuation(
        destinations.length == 1 ? '다음 단계' : '다음 단계 선택',
        [
          for (final state in destinations)
            (key: state.key, journey: null, step: null),
        ],
      );
    }
    final index = board.states.indexWhere((state) => state.key == current.key);
    final following = board.states.elementAtOrNull(index + 1);
    if (following == null) return const StoryboardContinuation('보드로 돌아가기', []);
    // A review-order shortcut is independent of the application's transitions.
    return StoryboardContinuation('다음 검토 행', [
      (key: following.key, journey: null, step: null),
    ]);
  }
}
