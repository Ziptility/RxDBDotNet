// example/livedocs-client/src/env.d.ts
declare global {
  namespace NodeJS {
    interface ProcessEnv {
      readonly NEXT_PUBLIC_GRAPHQL_ENDPOINT?: string;
      readonly NEXT_PUBLIC_WS_ENDPOINT?: string;
      readonly NEXT_PUBLIC_DEFAULT_JWT_TOKEN?: string;
    }
  }
}

export {};
