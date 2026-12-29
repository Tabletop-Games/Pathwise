export function Board() {
  return (
    <svg className="board" viewBox="0 0 196 146" aria-hidden="true">
      {Array.from({length: 12}, (_, i) => (
        <rect key={i} x={i%4*50} y={Math.floor(i/4)*50} width="46" height="46" rx="12"
          fill={i===0 || i===3 ? 'var(--tile)' : 'var(--covered)'} />
      ))}
      <path d="M23 123V73H73V23H123V73H173V123H73" stroke="var(--route)"
        strokeWidth="12" strokeLinejoin="round" strokeLinecap="round" fill="none"/>
      {[[23,123],[123,23],[73,123]].map(([x,y],i) => (
        <g key={i}>
          <circle cx={x} cy={y} r="17" fill={i===2 ? 'var(--gold)' : 'var(--route)'} />
          <text x={x} y={y+7} textAnchor="middle" fill={i===2 ? '#342b17' : 'var(--on-route)'}
            fontWeight="800" fontSize="21">{i+1}</text>
        </g>
      ))}
    </svg>
  );
}
