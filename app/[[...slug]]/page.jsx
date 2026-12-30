import { Board } from "../Board";
import { source, repo, base } from "../source";
import {
  DocsPage,
  DocsBody,
  DocsTitle,
  DocsDescription,
  EditOnGitHub,
} from "fumadocs-ui/layouts/glass/page";
import components from "fumadocs-ui/mdx";
import { notFound } from "next/navigation";
import Link from "next/link";
const play =
  "https://play.google.com/store/apps/details?id=com.shenmareparas.pathwise";
export function generateStaticParams() {
  return [{ slug: [] }, ...source.generateParams()];
}
export async function generateMetadata({ params }) {
  const { slug } = await params;
  const page = source.getPage(slug);
  const title =
    (page?.data.title ?? "One path through every tile") + " · Pathwise";
  const description =
    page?.data.description ??
    "Explore Pathwise, a route puzzle for Android. Learn the rules, plan your Journey and discover how each board is built.";
  const url = base + (page ? page.url + "/" : "/");
  return {
    title,
    description,
    alternates: { canonical: url },
    openGraph: { title, description, url, images: [base + "/share.png"] },
    twitter: { card: "summary_large_image", images: [base + "/share.png"] },
  };
}
function MobileBrand() {
  return (
    <Link href="/" className="mobile-brand">
      <img width="30" height="30" src="/Pathwise/icon.png" alt="" />
      Pathwise
    </Link>
  );
}
function Home() {
  return (
    <DocsPage full>
      <MobileBrand />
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
      <div className="hero">
        <div>
          <p className="kicker">Tabletop Games · Android</p>
          <h1>
            One path.
            <br />
            Every tile.
          </h1>
          <p>
            Start at 1. Connect the checkpoints in order, covering the whole
            board without crossing your trail.
          </p>
          <div className="actions">
            <Link href="/play/start">How to play</Link>
            <a href={play}>Google Play · testers ↗</a>
          </div>
        </div>
        <picture>
          <img
            alt="Pathwise level one, with an open grid and numbered checkpoints"
            src="/Pathwise/level-one-field.webp"
          />
          <img
            alt="Level one in the Blackwater theme"
            src="/Pathwise/level-one-blackwater.webp"
          />
        </picture>
      </div>
      <div className="routes">
        {[
          [
            "play/gameplay",
            "Explore the rules",
            "From your first turn to portals and gates.",
          ],
          [
            "engineering/puzzle-engine",
            "Inside the engine",
            "How a puzzle earns its unique solution.",
          ],
          [
            "development/development",
            "Build Pathwise",
            "Set up Flutter and run the Android tests.",
          ],
        ].map(([path, label, sub]) => (
          <Link key={path} href={"/" + path}>
            <strong>{label} →</strong>
            {sub}
          </Link>
        ))}
      </div>
      <section className="gallery">
        <h2>Daily puzzles and timed runs</h2>
        <div>
          {[
            [
              "daily-gameplay",
              "Daily Challenge",
              "Solve three boards in sequence.",
            ],
            [
              "time-attack-gameplay",
              "Time Attack",
              "Race the clock for one, three or five minutes.",
            ],
            [
              "active-streak",
              "Daily streak",
              "Come back tomorrow to extend your streak.",
            ],
          ].map(([file, label, copy]) => (
            <figure key={file}>
              <img
                loading="lazy"
                src={"/Pathwise/" + file + ".png"}
                alt={label + " in Pathwise on Android"}
              />
              <figcaption>
                <strong>{label}</strong>
                {copy}
              </figcaption>
            </figure>
          ))}
        </div>
      </section>
      <div className="actions">
        <Link href="/legal/privacy-policy">Privacy Policy</Link>
        <Link href="/legal/terms-of-service">Terms of Service</Link>
        <Link href="/project/credits">Credits</Link>
      </div>
    </DocsPage>
  );
}
export default async function Page({ params }) {
  const { slug } = await params;
  if (!slug?.length) return <Home />;
  const page = source.getPage(slug);
  if (!page) notFound();
  const legal = slug[0] === "legal";
  const { body: Body, toc, title, description } = page.data;
  return (
    <DocsPage toc={toc}>
      {legal ? (
        <div className="policy-heading">
          <DocsTitle>{title}</DocsTitle>
          <Board />
        </div>
      ) : (
        <>
          <DocsTitle>{title}</DocsTitle>
          <DocsDescription>{description}</DocsDescription>
        </>
      )}
      <DocsBody className={legal ? "policy" : undefined}>
        <Body components={components} />
      </DocsBody>
      <div className="flex flex-wrap items-center gap-4 text-sm text-fd-muted-foreground">
        <EditOnGitHub href={repo + "/edit/gh-pages/content/" + page.path} />
        <a href={"/Pathwise/md/" + page.path.slice(0, -1)}>Markdown</a>
        <a href={repo + "/tree/main"}>Source</a>
      </div>
    </DocsPage>
  );
}
