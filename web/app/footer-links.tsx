import { site } from "../content/pages";

export function FooterLinks() {
  return <>
    <a href={`mailto:${site.supportEmail}`}>Support</a>
    <a href={site.source}>GitHub</a>
    <a href={`${site.source}/blob/main/CODE_OF_CONDUCT.md`}>Code of Conduct</a>
  </>;
}
