export async function exportTourLazy(
  scenes,
  tourName,
  logo,
  includeLogo,
  projectData,
  signal,
  onProgress,
  opId,
  publishProfiles,
) {
  let mod;
  try {
    mod = await import("./Exporter.bs.js");
  } catch (error) {
    /* The exporter is a lazily loaded chunk. When that chunk fails to arrive -
       a flaky connection, a dev server under load - the person pressed Publish
       and nothing happened. Say what happened and that trying again is the
       move, instead of surfacing a loader's internal message. */
    throw new Error(
      "ExporterUnavailable: the export module did not load (" +
        String((error && error.message) || error) +
        "). Check your connection and press Publish again.",
    );
  }
  return mod.exportTour(
    scenes,
    tourName,
    logo,
    includeLogo,
    projectData,
    signal,
    onProgress,
    opId,
    publishProfiles,
  );
}

export async function startTeaserLazy(
  format,
  styleId,
  panSpeedId,
  getState,
  dispatch,
  signal,
  onCancel,
) {
  const mod = await import("./Teaser.bs.js");
  return mod.startHeadlessTeaserWithStyle(
    format,
    styleId,
    panSpeedId,
    getState,
    dispatch,
    signal,
    onCancel,
  );
}

export async function generateExifReportLazy(reportData) {
  const mod = await import("./ExifReportGenerator.bs.js");
  return mod.generateExifReport(reportData);
}

export async function downloadExifReportLazy(content) {
  const mod = await import("./ExifReportGenerator.bs.js");
  return mod.downloadExifReport(content);
}

export async function extractExifFromFileLazy(file) {
  const mod = await import("./ExifParserFacade.bs.js");
  return mod.extractExifFromFile(file);
}
