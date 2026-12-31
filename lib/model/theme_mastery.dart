enum ThemeStage {
  original('Original', 0),
  craft('Inlaid Tiles', 250),
  living('Living Scenery', 500),
  weather('Weather', 1000);

  const ThemeStage(this.title, this.price);
  final String title;
  final int price;
  bool get hasTiles => index >= craft.index;
  bool get hasScenery => index >= living.index;
  bool get hasWeather => this == weather;
  ThemeStage? get next => this == values.last ? null : values[index + 1];
  static ThemeStage fromRank(int? rank) =>
      values[(rank ?? 0).clamp(0, values.last.index)];
}
