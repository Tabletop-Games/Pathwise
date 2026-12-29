enum ThemeStage {
  original('Original', 0),
  living('Living scenery', 500),
  craft('Inlaid tiles', 2000),
  weather('Weather', 6000),
  dusk('Day and night', 15000);

  const ThemeStage(this.title, this.price);
  final String title;
  final int price;
  int cost({required bool first}) => first ? price ~/ 10 : price;
  ThemeStage? get next => this == values.last ? null : values[index + 1];
  static ThemeStage fromRank(int? rank) =>
      values[(rank ?? 0).clamp(0, values.last.index)];
}
