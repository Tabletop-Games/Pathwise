import { defineDocs } from "fumadocs-mdx/macro";
const docs = defineDocs({ dir: "content", docs: { async: false } });
import { loader } from "fumadocs-core/source";
export const source = loader({ baseUrl: "/", source: docs.toFumadocsSource() });
export const repo = "https://github.com/Tabletop-Games/Pathwise";
export const base = "https://tabletop-games.github.io/Pathwise";
