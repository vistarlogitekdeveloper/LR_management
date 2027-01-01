/// The app's whole type scale: four sizes and no others. Hierarchy inside a
/// size comes from weight and colour, never from a fifth size.
abstract final class AppType {
  /// Labels, captions, badges, table headings.
  static const double small = 12;

  /// Everything people read or type: body text, fields, buttons, table cells.
  static const double body = 14;

  /// Titles of cards, sections and dialogs; the page title on phones.
  static const double title = 18;

  /// The one thing to see first: the page title and the key figures.
  static const double display = 24;
}
