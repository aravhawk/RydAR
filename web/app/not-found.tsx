import { Information } from "./information";

export const metadata = { title: "Page Not Found | RydAR", robots: "noindex" };

export default function NotFound() {
  return <Information page={{
    heading: "Page not found.", intro: "That address doesn’t lead anywhere.",
    action: ["Open the map", "/"], blocks: [],
  }} hoist={false} />;
}
