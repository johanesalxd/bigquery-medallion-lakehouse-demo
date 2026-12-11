/**
 * cdc_helpers.js - Standardized Change Data Capture Deduplication Helpers for Dataform.
 *
 * Implements the deterministic CDC deduplication contract:
 *   1. Partitions by business primary key(s)
 *   2. Orders by `datastream_metadata.source_timestamp DESC` and zero-padded `change_sequence_number` segments
 *      so variable-length hex WAL LSN triplets (`A/B/C`) sort in true ordinal order across hex digit boundaries
 *      (or `datastream_metadata.sort_keys[SAFE_OFFSET(0)] DESC` where `sort_keys` element extraction is used).
 *   3. Deterministic `change_type` tie-breaker (`DELETE` > `UPDATE-INSERT`/`UPDATE` > `INSERT` > `UPDATE-DELETE`)
 *      so after-images beat before-images and same-millisecond deletes are never resurrected.
 *   4. Filters out `DELETE` and `UPDATE-DELETE` operations post-ranking to suppress deleted records.
 */

/**
 * Returns a GoogleSQL expression that zero-pads a 3-segment slash-delimited
 * WAL LSN / change_sequence_number string (e.g., `0/1A2B3C/4D`) to 16 chars per
 * segment for exact lexicographical ordering.
 */
function zeroPadLsnSql(expr = "datastream_metadata.change_sequence_number") {
  return `CONCAT(
    LPAD(COALESCE(SPLIT(${expr}, '/')[SAFE_OFFSET(0)], ''), 16, '0'), '/',
    LPAD(COALESCE(SPLIT(${expr}, '/')[SAFE_OFFSET(1)], ''), 16, '0'), '/',
    LPAD(COALESCE(SPLIT(${expr}, '/')[SAFE_OFFSET(2)], ''), 16, '0')
  )`;
}

/**
 * Returns a deterministic numeric rank expression for Datastream `change_type`
 * tie-breaking (`DELETE`=3 > `UPDATE-INSERT`/`UPDATE`=2 > `INSERT`=1 > `UPDATE-DELETE`=0).
 */
function changeTypeRankSql(expr = "datastream_metadata.change_type") {
  return `CASE ${expr}
    WHEN 'DELETE' THEN 3
    WHEN 'UPDATE-INSERT' THEN 2
    WHEN 'UPDATE' THEN 2
    WHEN 'INSERT' THEN 1
    WHEN 'UPDATE-DELETE' THEN 0
    ELSE 1
  END`;
}

function deduplicateCDC(sourceTable, primaryKeys, whereClause = "1=1") {
  const pkList = Array.isArray(primaryKeys) ? primaryKeys.join(", ") : primaryKeys;
  return `
    WITH ranked AS (
      SELECT
        *,
        ROW_NUMBER() OVER (
          PARTITION BY ${pkList}
          ORDER BY
            datastream_metadata.source_timestamp DESC,
            ${zeroPadLsnSql("datastream_metadata.change_sequence_number")} DESC,
            ${changeTypeRankSql("datastream_metadata.change_type")} DESC
        ) AS _cdc_rn
      FROM
        ${sourceTable}
      WHERE
        ${whereClause}
    )
    SELECT
      * EXCEPT(_cdc_rn)
    FROM
      ranked
    WHERE
      _cdc_rn = 1
      AND (datastream_metadata.change_type IS NULL OR datastream_metadata.change_type NOT IN ('DELETE', 'UPDATE-DELETE'))
  `;
}

module.exports = {
  zeroPadLsnSql,
  changeTypeRankSql,
  deduplicateCDC
};
