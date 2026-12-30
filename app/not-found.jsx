import Link from "next/link";
import {
  DocsPage,
  DocsTitle,
  DocsDescription,
} from "fumadocs-ui/layouts/glass/page";
export default function Missing() {
  return (
    <DocsPage full>
      <div className="hero">
        <div>
          <p className="kicker">Pathwise · 404</p>
          <DocsTitle>This path ends here</DocsTitle>
          <DocsDescription>
            Try a different route or search the guides.
          </DocsDescription>
          <div className="actions">
            <Link href="/">Back to Pathwise</Link>
            <Link href="/play/start">How to play</Link>
          </div>
        </div>
        <picture>
          <img alt="" src="/Pathwise/level-one-field.webp" />
          <img alt="" src="/Pathwise/level-one-blackwater.webp" />
        </picture>
      </div>
    </DocsPage>
  );
}
