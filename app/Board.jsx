// Row-major cells from main's docs/media/pathwise-feature-graphic.png.
const checkpoints = [10, 5, 11, 7, 2, 8, 13, 18, 16];
const route = [10, 5, 0, 1, 6, 11, 12, 7, 2, 3, 4, 9, 8];
const x = cell => (cell % 5) * 100 + 50;
const y = cell => Math.floor(cell / 5) * 100 + 50;

export function Board() {
  return (
    <svg className="board" viewBox="-8 -8 516 516" aria-hidden="true">
      <rect x="-4" y="-4" width="508" height="508" rx="40"
        fill="var(--surface)" stroke="var(--gold)" strokeWidth="8"/>
      {Array.from({ length: 25 }, (_, cell) => (
        <rect key={cell} x={x(cell)-47} y={y(cell)-47} width="94" height="94"
          rx={cell === 0 || cell === 4 || cell === 20 || cell === 24 ? 25 : 8}
          fill={route.includes(cell) ? 'var(--covered)' : 'var(--tile)'} />
      ))}
      <polyline points={route.map(cell => [x(cell), y(cell)].join(',')).join(' ')}
        stroke="var(--route)" strokeWidth="26" strokeLinejoin="round" fill="none"/>
      {checkpoints.map((cell, i) => {
        const tip = cell === route.at(-1);
        const visited = route.includes(cell);
        return (
          <g key={cell} transform={`translate(${x(cell)} ${y(cell)})`}>
            <circle cy="3" r="32" fill="#80551b"/>
            <circle r="30" stroke="#b8802c" strokeWidth="4"
              fill={tip ? 'var(--gold)' : visited ? 'var(--route)' : 'var(--surface)'}/>
            <text y="11" textAnchor="middle" fontWeight="800" fontSize="34"
              fill={tip ? '#342b17' : visited ? 'var(--on-route)' : 'var(--ink)'}>
              {i+1}
            </text>
          </g>
        );
      })}
    </svg>
  );
}
