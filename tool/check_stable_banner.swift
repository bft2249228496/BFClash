// Supplement the AOT check with an actual, full-size Android launch screenshot.
// This checks the red diagonal Flutter PRE/DEBUG stripe, including RTL screens.
import AppKit
import Foundation

func reject(_ reason: String) -> Never {
    FileHandle.standardError.write(Data((reason + "\n").utf8))
    exit(1)
}
guard CommandLine.arguments.count == 2,
      let data = try? Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])),
      let image = NSBitmapImageRep(data: data),
      image.pixelsWide >= 320, image.pixelsHigh >= 320
else { reject("Expected a full-size launch screenshot") }

let size = min(image.pixelsWide / 2, 320)
for right in [false, true] {
    var diagonals = [Int](repeating: 0, count: size)
    for y in 0..<size {
        for x in 0..<(size - y) {
            let col = right ? image.pixelsWide - 1 - x : x
            guard let c = image.colorAt(x: col, y: y)?.usingColorSpace(.sRGB)
            else { reject("Unreadable pixel") }
            if c.redComponent > 0.33 && c.greenComponent < c.redComponent * 0.48 &&
                c.blueComponent < c.redComponent * 0.48 {
                diagonals[x + y] += 1
            }
        }
    }
    let stripes = (32..<size).filter { diagonals[$0] * 100 > ($0 + 1) * 55 }
    if stripes.count >= 6 {
        reject("Possible release banner: \(stripes.count) red diagonals, inspect the launch screen")
    }
}
print("No red Flutter banner detected")
