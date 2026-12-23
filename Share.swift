import SwiftUI

struct SurfCard: View {
  let rows: [(String, Meter)]
  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      HStack {
        Image(nsImage: NSImage(named: "Brand") ?? NSApp.applicationIconImage).resizable().frame(
          width: 48, height: 48)
        Text("QuotaSurf").font(.system(size: 26, weight: .bold, design: .rounded))
        Spacer()
        Text(Date.now.formatted(date: .abbreviated, time: .omitted)).foregroundStyle(
          .white.opacity(0.75))
      }
      Text("AI quota remaining").font(.system(size: 32, weight: .bold, design: .rounded))
      ForEach(rows.indices, id: \.self) { i in
        let (name, row) = rows[i]
        let tint: Color =
          row.window.place == .shortDial
          ? Color(red: 0.33, green: 0.97, blue: 0.84) : Color(red: 0.74, green: 0.68, blue: 1)
        HStack(spacing: 14) {
          Text(name + (row.group.isEmpty ? "" : " · " + row.shortGroup)).frame(
            width: 212, alignment: .leading
          ).lineLimit(1).minimumScaleFactor(0.7)
          Text(row.window.rawValue).foregroundStyle(.white.opacity(0.75)).frame(
            width: 78, alignment: .leading)
          Capsule().fill(.white.opacity(0.15)).frame(width: 150, height: 10).overlay(
            alignment: .leading
          ) {
            Capsule().fill(tint).frame(width: row.left * 1.5)
          }
          Text(row.percent).bold().monospacedDigit().frame(width: 74, alignment: .trailing)
        }.font(.system(size: 17))
      }
    }.foregroundStyle(.white).padding(36).background(
      LinearGradient(
        colors: [
          Color(red: 0.14, green: 0.09, blue: 0.36), Color(red: 0.04, green: 0.08, blue: 0.19),
          Color(red: 0, green: 0.25, blue: 0.32),
        ], startPoint: .topLeading, endPoint: .bottomTrailing))
  }
  @MainActor func image() -> NSImage? {
    let renderer = ImageRenderer(content: self)
    renderer.scale = 2
    return renderer.nsImage
  }
}
