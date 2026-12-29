import { DocsPage, DocsTitle, DocsBody } from 'fumadocs-ui/layouts/flux/page';
import { Board } from './Board';
import { sections } from './sections';
import { content } from './content';

export default function Policy() {
  return <DocsPage full breadcrumb={{ enabled: false }} footer={{ enabled: false }}>
    <header id="top">
      <div className="brand"><img src="/Pathwise/icon.png" width="38" height="38" alt=""/>Pathwise</div>
      <div className="hero">
        <div>
          <DocsTitle>Privacy Policy</DocsTitle>
          <p>Effective <time dateTime="2026-12-24">December 24, 2026</time></p>
        </div>
        <Board/>
      </div>
      <p className="intro">Pathwise is an Android puzzle game by Paras Shenmare (Tabletop Games). Here’s what stays on your device, what other services receive, and how you can manage your data.</p>
    </header>
    <DocsBody>
      {sections.map(({id,title}, i) => <section key={id} id={id}>
        <h2><span aria-hidden="true">{i+1}</span>{title}</h2>
        {content[i]}
      </section>)}
    </DocsBody>
    <footer>Pathwise · com.shenmareparas.pathwise</footer>
  </DocsPage>;
}
