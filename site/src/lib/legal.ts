import type { MarkdownInstance } from "astro";

export interface LegalDocument {
  title: string;
  /** The effective date line, with the version for the Terms of Use. */
  stamp: string;
  lead: string;
  sections: { heading: string; html: string }[];
}

/** Splits a document from docs/legal, which the app also bundles, into its title, date, opening, and sections. */
export async function legalDocument(doc: MarkdownInstance<Record<string, never>>): Promise<LegalDocument> {
  const [head = "", ...parts] = (await doc.compiledContent()).split(/<h2[^>]*>/);
  const title = head.match(/<h1[^>]*>(.*?)<\/h1>/s)?.[1];
  const [stamp, lead] = [...head.matchAll(/<p>(.*?)<\/p>/gs)].map((m) => m[1]);
  if (!title || !stamp || !lead || !parts.length) throw new Error(`legal: ${doc.file} is missing its title, date, opening, or sections`);
  const sections = parts.map((part) => {
    const [heading = "", html = ""] = part.split("</h2>");
    return { heading, html };
  });
  return { title, stamp, lead, sections };
}
