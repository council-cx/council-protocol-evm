import { defineConfig } from "vocs/config";
import { sidebar as contractsSidebar } from "./vocs.sidebar.ts";

const contextSidebar = {
  text: "Context",
  items: [
    { text: "Introduction", link: "/context/INTRODUCTION" },
    { text: "How It Works", link: "/context/HOW_IT_WORKS" },
    { text: "Paid Product", link: "/context/PAID_PRODUCT" },
    { text: "Kleros Integration", link: "/context/KLEROS_INTEGRATION" },
    { text: "Private Blacklist", link: "/context/PRIVATE_BLACKLIST" },
    { text: "Subgraph", link: "/context/SUBGRAPH" },
  ],
};

export default defineConfig({
  title: "Council Protocol",
  editLink: {
    link: "https://github.com/council-cx/council-protocol-evm/edit/main/docs/:path",
  },
  codeHighlight: {
    fallbackLanguage: "txt",
    langs: [
      "bash",
      "diff",
      "html",
      "js",
      "json",
      "jsx",
      "markdown",
      "md",
      "mdx",
      "rust",
      "solidity",
      "toml",
      "ts",
      "tsx",
      "yaml",
      "zsh",
    ],
  },
  sidebar: [contextSidebar, ...contractsSidebar],
});
