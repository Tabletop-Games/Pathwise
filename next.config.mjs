import { createMDX } from "fumadocs-mdx/next";
export default createMDX({ macro: { include: ["**/app/source.js"] } })({
  output: "export",
  basePath: "/Pathwise",
  trailingSlash: true,
  devIndicators: false,
});
