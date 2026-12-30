// LevelOneBoardPreview at main e0de2af, rendered with board_stone,
// board_jade, board_ivory and the classic tip. Route: 11,15,14,10,6,7,3,2.
export function Board() {
  return (
    <div className="board" aria-hidden="true">
      <img
        className="field"
        src="/Pathwise/level-one-field.webp"
        width="1024"
        height="1024"
        alt=""
      />
      <img
        className="blackwater"
        src="/Pathwise/level-one-blackwater.webp"
        width="1024"
        height="1024"
        alt=""
      />
    </div>
  );
}
