/// <reference types="vite/client" />

interface ImportMetaEnv {
  readonly VITE_PREVIEW_COMMIT_SHA?: string;
}

interface ImportMeta {
  readonly env: ImportMetaEnv;
}
