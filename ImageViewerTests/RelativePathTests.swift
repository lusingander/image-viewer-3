import Foundation
import Testing

struct RelativePathTests {
    @Test func pathsStartAtTheOpenedFolder() {
        let root = URL.temporaryDirectory.appending(path: "写真", directoryHint: .isDirectory)
        let folder = root.appending(path: "寒色/夜 空", directoryHint: .isDirectory)
        let image = folder.appending(path: "星 #1 %20.png")

        #expect(root.pathRelativeToFolder(root) == ".")
        #expect(root.appending(path: "丸.jpg").pathRelativeToFolder(root) == "丸.jpg")
        #expect(folder.pathRelativeToFolder(root) == "寒色/夜 空")
        #expect(image.pathRelativeToFolder(root) == "寒色/夜 空/星 #1 %20.png")
    }

    @Test func similarFolderNamesDoNotMatch() {
        let root = URL.temporaryDirectory.appending(path: "写真", directoryHint: .isDirectory)
        let other = URL.temporaryDirectory.appending(path: "写真集/星.png")
        #expect(other.pathRelativeToFolder(root) == nil)
    }
}
