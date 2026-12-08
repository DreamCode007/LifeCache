/// String vocabularies shared by the database, the pipeline and the UI.
abstract final class Sources {
  static const photo = 'photo';
  static const screenshot = 'screenshot';
  static const audio = 'audio';
  static const location = 'location';
  static const calendar = 'calendar';
  static const message = 'message';
  static const usage = 'usage';
  static const document = 'document';
  static const health = 'health';
  static const journal = 'journal';
  static const user = 'user';

  /// Sources a person can connect or purge in the privacy screen.
  static const List<String> connectable = [photo, location, calendar, audio, usage, health];

  static String label(String s) => switch (s) {
        photo => 'Photos',
        screenshot => 'Screenshots',
        audio => 'Voice notes',
        location => 'Location',
        calendar => 'Calendar',
        message => 'Messages',
        usage => 'App activity',
        document => 'Documents',
        health => 'Health',
        journal => 'Journal',
        user => 'You',
        _ => s,
      };

  static String chip(String s) => switch (s) {
        photo => 'EXIF',
        screenshot => 'OCR',
        audio => 'Audio',
        location => 'GPS',
        calendar => 'Calendar',
        message => 'Message',
        usage => 'App usage',
        document => 'Share log',
        health => 'Health',
        journal => 'Journal',
        user => 'You',
        _ => s,
      };

  static String reason(String s) => switch (s) {
        photo => 'Reads photo timestamps and where they were taken. Photos are never copied.',
        screenshot => 'Reads text in screenshots on this device to understand what you were doing.',
        audio => 'Finds voice notes and (on demand) transcribes them on this device.',
        location => 'Detects the places you stayed, so events can be anchored in space and time.',
        calendar => 'Reads planned events. A plan is treated as intent, never as proof.',
        message => 'Reads message times and short snippets for events you select. Never your whole inbox.',
        usage => 'Reads which apps were in the foreground and when.',
        document => 'Notices documents you open or share, to line them up with events.',
        health => 'Reads steps and sleep intervals for the Body & Energy lens.',
        _ => '',
      };

  /// Core sources are requested first; extended ones need a second, explicit step.
  static bool isCore(String s) => s == photo || s == calendar || s == location;
}

abstract final class EventStatus {
  static const observed = 'observed';
  static const inferred = 'inferred';
  static const contested = 'contested';
  static const userConfirmed = 'user_confirmed';
  static const userRejected = 'user_rejected';
  static const planned = 'planned';
}

abstract final class EventKind {
  static const visit = 'visit';
  static const arrival = 'arrival';
  static const departure = 'departure';
  static const workSession = 'work_session';
  static const speech = 'speech';
  static const presentation = 'presentation';
  static const meeting = 'meeting';
  static const classKind = 'class';
  static const meal = 'meal';
  static const workout = 'workout';
  static const share = 'share';
  static const planned = 'planned';

  static bool isStructural(String k) => k == visit || k == arrival || k == departure;
}

abstract final class LinkRole {
  static const anchor = 'anchor';
  static const support = 'support';
  static const context = 'context';
  static const weak = 'weak';
}

abstract final class FeedbackKind {
  static const confirmEvent = 'confirm_event';
  static const rejectEvent = 'reject_event';
  static const editLabel = 'edit_label';
  static const resolveContradiction = 'resolve_contradiction';
  static const confirmInference = 'confirm_inference';
  static const rejectInference = 'reject_inference';
  static const all = [confirmEvent, rejectEvent, editLabel, resolveContradiction, confirmInference, rejectInference];
}

/// What the person sees on every node: where a claim comes from.
enum Provenance {
  observed('Observed'),
  inferred('Inferred'),
  selfReported('Self-reported'),
  contested('Contested'),
  planned('Planned');

  const Provenance(this.label);
  final String label;
}

/// The three home categories (coral / blue / teal in the design).
enum LifeDomain {
  work('WORK', 'Presentations, meetings, deadlines'),
  moves('MOVES', 'Places, arrivals, trips'),
  body('BODY', 'Meals, movement, rest');

  const LifeDomain(this.title, this.subtitle);
  final String title;
  final String subtitle;

  static LifeDomain forKind(String kind) => switch (kind) {
        EventKind.visit || EventKind.arrival || EventKind.departure => LifeDomain.moves,
        EventKind.meal || EventKind.workout => LifeDomain.body,
        _ => LifeDomain.work,
      };
}

enum Band {
  strong('Strong'),
  likely('Likely'),
  weak('Weak'),
  hidden('Hidden');

  const Band(this.label);
  final String label;
}
