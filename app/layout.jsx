import Provider from "./provider";
import { DocsLayout } from "fumadocs-ui/layouts/glass";
import { source, repo } from "./source";
import "./style.css";
export const metadata = {
  icons: { icon: "/Pathwise/icon.png", apple: "/Pathwise/icon.png" },
};
export default function Layout({ children }) {
  return (
    <html lang="en" suppressHydrationWarning>
      <body>
        <Provider>
          <DocsLayout
            tree={source.pageTree}
            nav={{
              title: (
                <span className="brand">
                  <img width="32" height="32" src="/Pathwise/icon.png" alt="" />
                  Pathwise
                </span>
              ),
              url: "/",
            }}
            links={[
              { text: "How to play", url: "/play/start" },
              { text: "Changelog", url: "/project/changelog" },
            ]}
            githubUrl={repo}
          >
            {children}
          </DocsLayout>
        </Provider>
      </body>
    </html>
  );
}
