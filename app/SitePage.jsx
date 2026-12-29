import { DocsPage, DocsTitle, DocsBody } from 'fumadocs-ui/layouts/flux/page';
import { Board } from './Board';
import { Flux } from './Flux';
import { SiteLinks } from './SiteLinks';

export function SitePage({ title, subtitle, intro, sections }) {
  return <Flux sections={sections.map(({id,title}) => ({id,title}))}>
  <DocsPage full breadcrumb={{ enabled: false }} footer={{ enabled: false }}>
    <header id="top">
      <a href="/Pathwise/" className="brand"><img src="/Pathwise/icon.png" width="38" height="38" alt=""/>Pathwise</a>
      <div className="hero">
        <div>
          <DocsTitle>{title}</DocsTitle>
          <p>{subtitle}</p>
        </div>
        <Board/>
      </div>
      <p className="intro">{intro}</p>
    </header>
    <DocsBody>
      {sections.map(({id,title,body}, i) => <section key={id} id={id}>
        <h2><span aria-hidden="true">{i+1}</span>{title}</h2>
        {body}
      </section>)}
    </DocsBody>
    <footer><nav aria-label="Site"><SiteLinks/></nav>Pathwise · Tabletop Games</footer>
  </DocsPage></Flux>;
}
