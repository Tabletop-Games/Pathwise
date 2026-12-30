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
        <div className="isolate">
          <Provider>
            <DocsLayout
              tree={source.pageTree}
              nav={{
                title: (
                  <span className="inline-flex items-center gap-2 leading-[18px]">
                    <img
                      className="rounded-sm"
                      width="18"
                      height="18"
                      src="/Pathwise/icon.png"
                      alt=""
                    />
                    Pathwise
                  </span>
                ),
                url: "/",
              }}
              githubUrl={repo}
            >
              {children}
            </DocsLayout>
          </Provider>
        </div>
      </body>
    </html>
  );
}
