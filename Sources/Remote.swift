import Foundation

/// `Tyler left-half` in a terminal asks the running app to run that command, and prints what
/// it answers. `Tyler status` asks whether it has Accessibility access.
enum Remote {
    static let request = Notification.Name("com.pdepablo.tyler.request")
    static let reply = Notification.Name("com.pdepablo.tyler.reply")

    /// Sends `command` to the running app and waits for its answer. False when nobody answers.
    static func send(_ command: String) -> Bool {
        let center = DistributedNotificationCenter.default()
        var answer: String?
        let observer = center.addObserver(forName: reply, object: nil, queue: .main) { note in
            answer = note.object as? String
        }
        center.postNotificationName(request, object: command, userInfo: nil, deliverImmediately: true)
        let deadline = Date().addingTimeInterval(3)
        while answer == nil, Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        center.removeObserver(observer)
        print(answer ?? "Tyler is not running")
        return answer != nil
    }

    static func answer(_ text: String) {
        DistributedNotificationCenter.default()
            .postNotificationName(reply, object: text, userInfo: nil, deliverImmediately: true)
    }
}
