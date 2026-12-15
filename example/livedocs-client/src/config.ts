// example/livedocs-client/src/config.ts
const readPublicEnv = (value: string | undefined, fallback: string): string => {
  const trimmed = value?.trim();
  return trimmed !== undefined && trimmed.length > 0 ? trimmed : fallback;
};

export const API_CONFIG = {
  GRAPHQL_ENDPOINT: readPublicEnv(process.env.NEXT_PUBLIC_GRAPHQL_ENDPOINT, 'http://localhost:5414/graphql'),
  WS_ENDPOINT: readPublicEnv(process.env.NEXT_PUBLIC_WS_ENDPOINT, 'ws://localhost:5414/graphql'),
  DEFAULT_JWT_TOKEN: readPublicEnv(process.env.NEXT_PUBLIC_DEFAULT_JWT_TOKEN, ''),
} as const;
