// Interpolates a 24 fps clip to 120 fps with VTLowLatencyFrameInterpolation. usage: gen <in> <out.mov>
import AVFoundation
import VideoToolbox
let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let track = try await asset.loadTracks(withMediaType: .video)[0]
let sz = try await track.load(.naturalSize); let W = Int(sz.width), H = Int(sz.height)
let c = VTLowLatencyFrameInterpolationConfiguration(frameWidth: W, frameHeight: H, numberOfInterpolatedFrames: 4)!
let reader = try AVAssetReader(asset: asset)
let out = AVAssetReaderTrackOutput(track: track, outputSettings: c.sourcePixelBufferAttributes)
reader.add(out); reader.startReading()
var f: [CVPixelBuffer] = []
while let s = out.copyNextSampleBuffer() { f.append(CMSampleBufferGetImageBuffer(s)!) }
var dpool: CVPixelBufferPool?; CVPixelBufferPoolCreate(nil, nil, c.destinationPixelBufferAttributes as CFDictionary, &dpool)
let p = VTFrameProcessor(); try p.startSession(configuration: c)
let dst = URL(fileURLWithPath: CommandLine.arguments[2]); try? FileManager.default.removeItem(at: dst)
let writer = try AVAssetWriter(outputURL: dst, fileType: .mov)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.proRes422HQ, AVVideoWidthKey: W, AVVideoHeightKey: H])
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
var tx: VTPixelTransferSession?; VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &tx)
var n: Int64 = 0
func put(_ src: CVPixelBuffer) {
  var b: CVPixelBuffer?
  CVPixelBufferCreate(nil, W, H, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &b)
  guard VTPixelTransferSessionTransferImage(tx!, from: src, to: b!) == noErr else { fatalError("transfer") }
  while !input.isReadyForMoreMediaData { usleep(1000) }
  adaptor.append(b!, withPresentationTime: CMTime(value: n, timescale: 120)); n += 1
}
for i in 0..<f.count - 1 {
  var bs: [CVPixelBuffer] = []; var ds: [VTFrameProcessorFrame] = []
  for k in 1...4 { var d: CVPixelBuffer?; CVPixelBufferPoolCreatePixelBuffer(nil, dpool!, &d); bs.append(d!)
    ds.append(VTFrameProcessorFrame(buffer: d!, presentationTimeStamp: CMTime(value: Int64(i * 5 + k), timescale: 120))!) }
  let prm = VTLowLatencyFrameInterpolationParameters(
    sourceFrame: VTFrameProcessorFrame(buffer: f[i + 1], presentationTimeStamp: CMTime(value: Int64(i + 1), timescale: 24))!,
    previousFrame: VTFrameProcessorFrame(buffer: f[i], presentationTimeStamp: CMTime(value: Int64(i), timescale: 24))!,
    interpolationPhase: [0.2, 0.4, 0.6, 0.8], destinationFrames: ds)!
  for try await _ in p.process(parameters: prm) {}
  put(f[i]); bs.forEach(put)
}
put(f[f.count - 1]); p.endSession(); input.markAsFinished(); await writer.finishWriting()
print("wrote \(n) frames \(W)x\(H)", writer.error as Any)
