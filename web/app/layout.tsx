import type { Metadata, Viewport } from "next";

export const viewport: Viewport = { themeColor: "#062e38" };
export const metadata: Metadata = {
  icons: {
    icon: [{ url: "/favicon.ico", sizes: "32x32" }, { url: "/logo.svg", type: "image/svg+xml" }],
    apple: "/apple-touch-icon.png",
  },
};

export default function Layout({children}: {children: React.ReactNode}) {
  return <html lang="en"><body>{children}</body></html>;
}
