import Link from "next/link";
export default function Missing() {
  return (
    <article className="p-12">
      <h1 className="text-4xl font-bold">404 · This path ends here</h1>
      <Link className="underline" href="/">
        Return to Pathwise
      </Link>
    </article>
  );
}
