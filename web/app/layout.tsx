import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "Train Z — Super Admin Portal",
  description: "Manage trainers, clients, plans and payments",
};

export default function RootLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en" className="h-full bg-gray-50">
      <body className="h-full">{children}</body>
    </html>
  );
}
