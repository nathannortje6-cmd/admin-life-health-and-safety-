import React from "react";
import ReactDOM from "react-dom/client";
import App from "./App";
import logoUrl from "../admin life health and safety .jpeg";
import "./styles.css";

document.title = "Admin Life Health & Safety";
for (const rel of ["icon", "apple-touch-icon"]) {
  let link = document.querySelector<HTMLLinkElement>(`link[rel="${rel}"]`);
  if (!link) { link = document.createElement("link"); link.rel = rel; document.head.appendChild(link); }
  link.href = logoUrl;
}
ReactDOM.createRoot(document.getElementById("root")!).render(<React.StrictMode><App/></React.StrictMode>);
