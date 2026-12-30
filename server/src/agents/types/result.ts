export interface MutationResult {
  ok: boolean;
  error?: string;
  notFound?: boolean;
  conflict?: boolean;
  queued?: boolean;
  cleared?: number;
}
