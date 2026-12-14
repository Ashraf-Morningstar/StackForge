import React from "react";

export const metadata = {
  title: "Full-Stack Next.js Starter",
  description: "Next.js + React + TypeScript + Tailwind + Bootstrap",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
