import { notFound } from "next/navigation";
import { pages } from "../../content/pages";
import { metadataFor, StructuredData } from "../seo";
import { Information } from "../information";

type Props = { params: Promise<{slug: string}> };
export const dynamicParams = false;

export function generateStaticParams() {
  return pages.map(page => ({slug: page.path.slice(1)}));
}

async function lookup({params}: Props) {
  const {slug} = await params;
  return pages.find(page => page.path === `/${slug}`) ?? notFound();
}

export async function generateMetadata(props: Props) {
  return metadataFor(await lookup(props));
}

export default async function Page(props: Props) {
  const page = await lookup(props);
  return <>
    <StructuredData page={page} />
    <Information page={page} />
  </>;
}
