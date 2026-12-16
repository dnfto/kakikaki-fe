type Reply = { data: unknown; error: { code?: string } | null; status: number };

// complete_diary_analysis locks and checks processing, owner and original
// before writing anything. A lost acknowledgement can therefore be retried
// without charging, running inference or attaching recommendations twice.
export async function saveCorrection(
  write: (includeRecommendations: boolean) => PromiseLike<Reply>,
  hasRecommendations: boolean,
  stages: Record<string, number> = {},
): Promise<boolean> {
  const start = performance.now();
  let includeRecommendations = hasRecommendations;
  for (let attempt = 0; attempt < 2; attempt++) {
    let result: Reply;
    try {
      result = await write(includeRecommendations);
    } catch {
      // PostgREST usually represents transport errors with status zero.
      result = { data: null, error: {}, status: 0 };
    }
    // Keep failed saves observable too. Never include response bodies,
    // statement text, provider errors or database messages in timing logs.
    stages.saveMs = performance.now() - start;
    stages.saveAttempts = attempt + 1;
    stages.saveStatus = Number.isInteger(result.status) ? result.status : 0;
    if (result.error?.code === '57014') stages.saveCanceled = (stages.saveCanceled ?? 0) + 1;
    if (!stages.saveStatus) stages.saveTransportErrors = (stages.saveTransportErrors ?? 0) + 1;
    if (!result.error && typeof result.data === 'boolean') return result.data;
    if (attempt === 1) break;
    const code = result.error?.code;
    if (code === '23503' && includeRecommendations) {
      // A recommended entry may have disappeared since lookup. The failed
      // transaction rolled back, so commit just the validated correction.
      includeRecommendations = false;
    } else if (
      result.status === 0 ||
      result.status === 408 ||
      result.status >= 500 ||
      code === '57014' ||
      code === '40001' ||
      code === '40P01'
    ) {
      await new Promise((resolve) => setTimeout(resolve, 250));
    } else break;
  }
  // Never propagate a database message containing submitted values.
  throw new Error('Diary completion unavailable');
}
