import { source, repo, base } from "../source";
import {
  DocsPage,
  DocsTitle,
  DocsDescription,
  DocsBody,
  EditOnGitHub,
  MarkdownCopyButton,
  ViewOptionsPopover,
} from "fumadocs-ui/layouts/glass/page";
import components from "fumadocs-ui/mdx";
import { notFound } from "next/navigation";

export function generateStaticParams() {
  return source.generateParams();
}
export async function generateMetadata({ params }) {
  const page = source.getPage((await params).slug ?? []);
  if (!page) notFound();
  const title =
    page.url === "/"
      ? "Pathwise · Tabletop Games"
      : page.data.title + " · Pathwise";
  const description = page.data.description;
  const url = base + page.url.replace(/\/?$/, "/");
  return {
    title,
    description,
    alternates: { canonical: url },
    openGraph: { title, description, url, images: [base + "/share.png"] },
    twitter: { card: "summary_large_image", images: [base + "/share.png"] },
  };
}
export default async function Page({ params }) {
  const page = source.getPage((await params).slug ?? []);
  if (!page) notFound();
  const { body: Body, toc, title, description } = page.data;
  const markdownUrl = "/Pathwise/md/" + page.path.slice(0, -1);
  return (
    <DocsPage full toc={toc}>
      {page.url === "/" && (
        <script
          type="application/ld+json"
          dangerouslySetInnerHTML={{
            __html: JSON.stringify({
              "@context": "https://schema.org",
              "@type": "VideoGame",
              name: "Pathwise",
              operatingSystem: "Android",
              genre: "Puzzle",
              url: base + "/",
              image: base + "/share.png",
            }),
          }}
        />
      )}
      <DocsTitle>{title}</DocsTitle>
      <DocsDescription>{description}</DocsDescription>
      <DocsBody
        className={page.slugs[0] === "legal" ? "legal-sections" : undefined}
      >
        <Body components={components} />
      </DocsBody>
      <div className="flex flex-wrap items-center gap-2">
        <EditOnGitHub href={repo + "/edit/gh-pages/content/" + page.path} />
        <MarkdownCopyButton markdownUrl={markdownUrl} />
        <ViewOptionsPopover
          markdownUrl={markdownUrl}
          githubUrl={repo + "/blob/gh-pages/content/" + page.path}
        />
      </div>
    </DocsPage>
  );
}
