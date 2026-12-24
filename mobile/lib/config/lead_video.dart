/// Longest video an agent can add to a lead update.
const leadVideoMaxSeconds = 30;

/// The lead upload on the server takes files up to 10 MB. The app records at a bit rate that keeps 30 seconds
/// well under that (about 7 MB), and refuses a bigger file before uploading it.
const leadVideoMaxBytes = 9 * 1024 * 1024;
const leadVideoBitrate = 1800000;
const leadAudioBitrate = 64000;

/// Whether the Update Lead screen offers a short video next to the photos. Always on.
///
/// The video is uploaded like a photo (same route; the server accepts MP4, MOV and WEBM there) and its address
/// is saved in the lead's `images` list; the app tells a video from a photo by the file ending.
const leadVideoReady = true;

const _videoEndings = ['.mp4', '.mov', '.3gp', '.webm', '.mkv'];

/// Whether [url] (or a file path) is a video, going by its ending.
bool isVideoUrl(String url) {
  final clean = url.split('?').first.toLowerCase();
  return _videoEndings.any(clean.endsWith);
}
