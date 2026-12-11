/**
 * Sums `weight_kg` across bundle boxes, rounded to 3 decimal places.
 */
export function sumBundleBoxWeightKg(
  boxes: ReadonlyArray<{ weight_kg?: number | null }>,
): number {
  const total = boxes.reduce((sum, box) => sum + Number(box.weight_kg ?? 0), 0);
  return total > 0 ? Number(total.toFixed(3)) : 0;
}
