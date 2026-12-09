import Foundation

enum DuetooLog {
    private static let path = "/tmp/duetoo.log"
    private static let queue = DispatchQueue(label: "com.dutoo.log")
    
    static func log(_ message: String) {
        let line = "[\(timestamp())] \(message)\n"
        print(line, terminator: "")
        queue.async {
            let data = Data(line.utf8)
            if !FileManager.default.fileExists(atPath: path) {
                FileManager.default.createFile(atPath: path, contents: data)
                return
            }
            guard let handle = FileHandle(forWritingAtPath: path) else { return }
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        }
    }
    
    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter.string(from: Date())
    }
}
