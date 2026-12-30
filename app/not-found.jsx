import {
  DocsPage,
  DocsTitle,
  DocsDescription,
  DocsBody,
} from "fumadocs-ui/layouts/glass/page";
import { Cards, Card } from "fumadocs-ui/components/card";
export default function Missing() {
  return (
    <DocsPage full>
      <DocsTitle>Page not found</DocsTitle>
      <DocsDescription>
        Check the address or search for a guide.
      </DocsDescription>
      <DocsBody>
        <Cards>
          <Card title="Pathwise" href="/" />
          <Card title="How to play" href="/play/start/" />
        </Cards>
      </DocsBody>
    </DocsPage>
  );
}
