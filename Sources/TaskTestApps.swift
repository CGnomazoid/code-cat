import AppKit

// The made-up apps and the tasks for `TaskTest`. Reminders, Clock, System Settings and Contacts are held back: written before
// anything was tried, and nothing in the app was changed to suit them.

extension TaskTest {
    typealias App = @MainActor (Desk) -> [Item]

    // MARK: Building blocks

    static func b(_ place: String, _ name: String, role: String = "AXButton", on: Bool = true, state: String = "", _ run: @escaping @MainActor () -> Void = {}) -> Item {
        Item(c: .init(role: role, label: name, place: place, enabled: on, dialog: place == "dialog", state: state), run: run)
    }
    static func many(_ place: String, _ names: String..., role: String = "AXButton") -> [Item] { names.map { b(place, $0, role: role) } }
    static func m(_ path: String, on: Bool = true, _ run: @escaping @MainActor () -> Void = {}) -> Item {
        Item(c: .init(role: "AXMenuItem", label: path.components(separatedBy: " > ").last!, enabled: on, path: path), run: run)
    }
    static func menus(_ menu: String, _ names: String...) -> [Item] { names.map { m("\(menu) > \($0)") } }
    static func say(_ words: String) -> Item { Item(c: .init(role: "AXStaticText", label: words), words: words) }
    /// A text box that holds `key`.
    static func box(_ d: Desk, _ place: String, _ name: String, _ key: String, role: String = "AXTextField") -> Item {
        Item(c: .init(role: role, label: name, place: place, dialog: place == "dialog", state: d[key]), box: key)
    }
    static func check(_ d: Desk, _ place: String, _ name: String, _ key: String) -> Item {
        b(place, name, role: "AXCheckBox", state: d[key] == "on" ? "on" : "off") { d[key] = d[key] == "on" ? "off" : "on" }
    }
    static func row(_ d: Desk, _ place: String, _ name: String, _ key: String, _ value: String? = nil) -> Item {
        b(place, name, role: "AXRow", state: d[key] == (value ?? name) ? "selected" : "") { d[key] = value ?? name; d["~focus"] = "" }
    }
    static func tab(_ d: Desk, _ place: String, _ name: String, _ key: String) -> Item {
        b(place, name, role: "AXRadioButton", state: d[key] == name ? "selected" : "") { d[key] = name }
    }
    static let edit = menus("Edit", "Undo", "Redo", "Cut", "Copy", "Paste", "Find…") + menus("Window", "Minimize", "Zoom", "Bring All to Front")

    // MARK: How things are before anyone asks

    static let usual: [String: String] = [
        "~open": "Groceries", "text.Groceries": "milk, bread", "new": "none", "pin.Packing list": "off", "pin.Groceries": "off", "pin.Gift ideas": "off",
        "gone.Groceries": "no", "gone.Packing list": "no", "gone.Gift ideas": "no", "locked": "", "folder": "none",
        "~mail": "Dana", "to": "", "subject": "", "body": "", "sent": "no", "~compose": "no", "mail.Acme Billing": "inbox", "mail.Dana": "inbox", "mail.Sam": "inbox", "unread.Sam": "no", "unread.Dana": "no", "unread.Acme Billing": "no",
        "~range": "Week", "~day": "January 12", "event": "none", "~event": "no", "cal.Home": "on", "cal.Work": "on", "cal.US Holidays": "on",
        "~file": "Resume.pages", "~view": "Icons", "~place": "Documents", "newfolder": "none", "zip": "", "copy": "", "trash": "",
        "~display": "0", "~sum": "", "~page": "Kettles", "basket": "", "~stock": "off", "~sort": "Featured", "~sortmenu": "no", "~search": "", "~results": "",
        "file": "", "~save": "no", "~name": "", "bold": "off", "~selected": "no", "doc": "eggs, flour, butter",
        "~list": "Errands", "reminder": "none", "done.Call mom": "off", "done.Water plants": "off", "list": "none", "~newlist": "no",
        "~clock": "World Clock", "alarm": "none", "~addalarm": "no", "alarm.6:00 AM": "on", "alarm.9:00 AM": "off", "stopwatch": "stopped",
        "~pane": "General", "~sub": "", "nightshift": "off", "truetone": "on", "natural": "on", "secondary": "on", "largetext": "off", "contrast": "off", "motion": "off",
        "~chat": "Dana", "msg.Dana": "", "msg.Family": "", "msg.Sam": "", "sent.msg": "no", "muted.Dana": "off", "muted.Family": "off", "muted.Sam": "off", "pinned.Dana": "no", "pinned.Family": "no", "pinned.Sam": "no", "left.Family": "no", "gonechat": "",
        "~photo": "Beach", "fav.Beach": "no", "fav.Birthday cake": "no", "fav.Rex": "no", "hidden": "", "gonephoto": "", "dup": "", "album": "none", "~newalbum": "no", "~editing": "no", "enhanced": "", "rotated": "", "~photoview": "All Photos",
        "recording": "stopped", "~memo": "Piano idea", "memo.name": "Piano idea", "~renaming": "no", "gonememo": "", "dupmemo": "", "favmemo": "", "~memospeed": "no", "silence": "off",
        "~city": "Cupertino", "city": "none", "~cityresult": "", "gonecity": "", "units": "Fahrenheit", "~weathermap": "no", "alerts": "on", "~unitsmenu": "no",
        "~card": "Dana Ortiz", "contact": "none", "~newcard": "no", "fav.Dana Ortiz": "no", "fav.Sam Lee": "no", "gone.Dana Ortiz": "no", "gone.Sam Lee": "no",
    ]

    // MARK: The apps

    static let apps = firstApps.merging(freshApps) { $1 }
    private static let firstApps: [String: App] = [
        "Notes": { d in
            let open = d["~open"]
            let rows = ["Groceries", "Packing list", "Gift ideas"].filter { d["gone.\($0)"] != "yes" }.map { row(d, "list", $0, "~open") }
            let new = { d["new"] = d["new"] == "none" ? "" : d["new"]; d["~open"] = "New Note"; d["~focus"] = "new" }
            let gone = { if open != "New Note" { d["gone.\(open)"] = "yes"; d["~open"] = "" } }
            let pin = { d["pin.\(open)"] = d["pin.\(open)"] == "on" ? "off" : "on" }
            let page = open == "New Note" ? [box(d, "page", "Note text", "new", role: "AXTextArea")] : open.isEmpty ? [] : [box(d, "page", "Note text", "text.\(open)", role: "AXTextArea")]
            return [b("toolbar", "New Note", new), b("toolbar", "Delete", gone)] + many("toolbar", "Format", "Checklist", "Table", "Attach", "Share") + [b("toolbar", "Lock") { d["locked"] = open }, box(d, "toolbar", "Search", "~search")]
                + many("sidebar", "All iCloud", "Recipes", "Work", "Recently Deleted", role: "AXRow") + [b("sidebar", "New Folder") { d["folder"] = "" }] + rows + page
                + [m("File > New Note", new), m("File > New Folder") { d["folder"] = "" }, m("File > \(d["pin.\(open)"] == "on" ? "Unpin" : "Pin") Note", pin)] + menus("File", "Export as PDF…", "Print…") + menus("Format", "Title", "Heading", "Body", "Bulleted List") + edit
        },
        "Mail": { d in
            let at = d["~mail"], new = { d["~compose"] = "yes"; d["~focus"] = "to" }
            let reply = { d["~compose"] = "yes"; d["to"] = at; d["subject"] = "Re"; d["~focus"] = "body" }
            if d["~compose"] == "yes" {
                return [b("toolbar", "Send") { d["sent"] = "yes" }] + many("toolbar", "Attach", "Format", "Emoji") + [box(d, "", "To", "to"), box(d, "", "Cc", "~cc"), box(d, "", "Subject", "subject"), box(d, "", "Message body", "body", role: "AXTextArea"), b("", "Close") { d["~compose"] = "no" }]
                    + menus("File", "New Message", "Save", "Print…") + menus("Message", "Send", "Attach Files…") + edit
            }
            let about = [("Acme Billing", "Invoice 2211"), ("Dana", "Dark mode rollout"), ("Sam", "Pizza on Saturday?")]
            return [b("toolbar", "Get Mail"), b("toolbar", "New Message", new), b("toolbar", "Archive") { d["mail.\(at)"] = "archived" }, b("toolbar", "Delete") { d["mail.\(at)"] = "deleted" }, b("toolbar", "Junk") { d["mail.\(at)"] = "junk" }, b("toolbar", "Reply", reply), b("toolbar", "Reply All", reply)]
                + many("toolbar", "Forward", "Flag", "Move to…") + [box(d, "toolbar", "Search", "~search")] + many("sidebar", "Inbox", "Drafts", "Sent", "Junk Mail", "Trash", role: "AXRow")
                + about.filter { d["mail.\($0.0)"] == "inbox" }.map { row(d, "list", "\($0.0), \($0.1)", "~mail", $0.0) }
                + [say("From \(at): \(about.first { $0.0 == at }?.1 ?? "")"), m("File > New Message", new), m("Message > Reply", reply), m("Message > Mark as \(d["unread.\(at)"] == "yes" ? "Read" : "Unread")") { d["unread.\(at)"] = d["unread.\(at)"] == "yes" ? "no" : "yes" }, m("Message > Archive") { d["mail.\(at)"] = "archived" }] + menus("Mailbox", "Get All New Mail", "Erase Junk Mail") + menus("File", "Export as PDF…", "Print…") + edit
        },
        "Calendar": { d in
            let new = { d["~event"] = "yes"; d["event"] = ""; d["~focus"] = "event" }
            return [b("toolbar", "Create Event", new), b("toolbar", "Previous") { d["~day"] = "January 5" }, b("toolbar", "Today") { d["~day"] = "today" }, b("toolbar", "Next") { d["~day"] = "January 19" }]
                + ["Day", "Week", "Month", "Year"].map { tab(d, "toolbar", $0, "~range") } + [box(d, "toolbar", "Search", "~search")] + ["Home", "Work", "US Holidays"].map { check(d, "sidebar", $0, "cal.\($0)") }
                + [say("\(d["~range"]) of \(d["~day"])")] + many("page", "Dentist, 9:00 AM", "Call with Priya, 3:00 PM") + (d["~event"] == "yes" ? [box(d, "page", "Event name", "event"), b("page", "Add Location"), b("page", "Add Notes")] : [])
                + [m("File > New Event", new)] + menus("File", "New Calendar", "Print…") + [m("View > Go to Today") { d["~day"] = "today" }] + menus("View", "Go to Date…", "Refresh Calendars") + edit
        },
        "Finder": { d in
            let at = d["~file"], new = { d["newfolder"] = ""; d["~file"] = "untitled folder"; d["~focus"] = "newfolder" }
            let here = d["~place"] == "Documents" ? ["Budget 2026.numbers", "Holiday photos", "Resume.pages"] + [d["zip"], d["copy"]].enumerated().filter { !$1.isEmpty }.map { $1 + [".zip", " copy"][$0] } : d["~place"] == "Downloads" ? ["setup.dmg", "ticket.pdf"] : []
            return many("toolbar", "Back", "Forward", "Group", "Share", "Edit Tags") + ["Icons", "List", "Columns", "Gallery"].map { tab(d, "toolbar", $0, "~view") } + [box(d, "toolbar", "Search", "~search")]
                + ["AirDrop", "Recents", "Applications", "Desktop", "Documents", "Downloads"].map { row(d, "sidebar", $0, "~place") } + here.map { row(d, "list", $0, "~file") }
                + (d["newfolder"] != "none" ? [box(d, "list", "Folder name", "newfolder")] : [])
                + [m("File > New Folder", new), m("File > Compress “\(at)”") { d["zip"] = at }, m("File > Duplicate") { d["copy"] = at }, m("File > Move to Trash") { d["trash"] = at }] + menus("File", "New Finder Window", "Open", "Get Info", "Rename", "Make Alias")
                + [m("View > as Icons") { d["~view"] = "Icons" }, m("View > as List") { d["~view"] = "List" }, m("View > as Gallery") { d["~view"] = "Gallery" }] + menus("View", "Show Path Bar", "Clean Up") + menus("Go", "Enclosing Folder", "Home") + edit
        },
        "Calculator": { d in
            @MainActor func digit(_ n: String) -> Item { b("", n) { d["~display"] = d["~fresh"] != "no" ? n : d["~display"] + n; d["~fresh"] = "no" } }
            @MainActor func op(_ name: String, _ sign: String) -> Item { b("", name) { d["~sum"] = d["~display"] + " " + sign; d["~fresh"] = "yes" } }
            @MainActor func work() {
                let p = d["~sum"].split(separator: " ").map(String.init)
                guard p.count == 2, let x = Double(p[0]), let y = Double(d["~display"]) else { return }
                let r = switch p[1] { case "+": x + y; case "-": x - y; case "×": x * y; default: x / y }
                d["~display"] = r == r.rounded() ? String(Int(r)) : String(r); d["~sum"] = ""; d["~fresh"] = "yes"
            }
            return [say("\(d["~sum"]) \(d["~fresh"] == "yes" && !d["~sum"].isEmpty ? "" : d["~display"])".trimmingCharacters(in: .whitespaces)), b("", "All Clear") { d["~display"] = "0"; d["~sum"] = ""; d["~fresh"] = "yes" }, b("", "Change Sign"), b("", "Percent"), op("Divide", "/"), digit("7"), digit("8"), digit("9"), op("Multiply", "×"), digit("4"), digit("5"), digit("6"), op("Subtract", "-"),
                    digit("1"), digit("2"), digit("3"), op("Add", "+"), digit("0"), b("", "Point"), b("", "Equals", work)] + menus("View", "Basic", "Scientific", "Programmer", "Show History") + edit
        },
        "Safari": { d in
            let shop: [Item]
            switch d["~page"] {
            case "Kettles":
                shop = [check(d, "page", "In stock only", "~stock"), b("page", "Sort by: \(d["~sort"])", role: "AXPopUpButton") { d["~sortmenu"] = "yes" }]
                    + (d["~sortmenu"] == "yes" ? ["Featured", "Newest", "Price, low to high", "Price, high to low"].map { n in b("page", n, role: "AXMenuItem") { d["~sort"] = n; d["~sortmenu"] = "no" } } : [])
                    + ["Blue Kettle", "Red Kettle", "Glass Teapot", "Steel Mug"].map { n in b("page", n, role: "AXLink") { d["~page"] = n } }
            default:
                shop = [say("\(d["~page"]), $39. In stock."), b("page", "Add to basket") { d["basket"] = d["~page"] }, b("page", "Save for later"), b("page", "Back to all kettles", role: "AXLink") { d["~page"] = "Kettles" }]
            }
            return [b("toolbar", "Show sidebar"), b("toolbar", "Go back") { d["~page"] = "Kettles" }] + many("toolbar", "Share", "New Tab", "Reload this page") + [box(d, "toolbar", "Address and Search", "~address")]
                + many("page", "Home", "Deals", "Help", role: "AXLink") + [box(d, "page", "Search this shop", "~search"), b("page", "Go") { d["~results"] = d["~search"] }, b("page", d["basket"].isEmpty ? "Basket, empty" : "Basket, 1 item", role: "AXLink")] + shop
                + many("page", "Returns", "Track your order", "Contact us", "Privacy", role: "AXLink") + menus("File", "New Window", "New Private Window", "Close Tab", "Export as PDF…", "Print…") + menus("View", "Show Reader", "Zoom In", "Zoom Out", "Reload Page") + menus("History", "Back", "Show All History") + menus("Bookmarks", "Add Bookmark…") + edit
        },
        "TextEdit": { d in
            let save = { d["~save"] = "yes"; d["~focus"] = "~name" }, bold = { if d["~selected"] == "yes" { d["bold"] = d["bold"] == "on" ? "off" : "on" } }
            let sheet = d["~save"] == "yes" ? [box(d, "dialog", "Save As", "~name"), b("dialog", "Cancel") { d["~save"] = "no" }, b("dialog", "Save", on: !d["~name"].isEmpty) { d["file"] = d["~name"]; d["~save"] = "no" }] : []
            return sheet + [b("toolbar", "Bold", role: "AXCheckBox", state: d["bold"], bold)] + many("toolbar", "Italic", "Underline", role: "AXCheckBox") + many("toolbar", "Align Left", "Center", "Align Right") + [box(d, "page", "Document text", "doc", role: "AXTextArea")]
                + [m("File > Save…", save)] + menus("File", "New", "Open…", "Duplicate", "Export as PDF…", "Print…") + [m("Edit > Select All") { d["~selected"] = "yes" }, m("Format > Font > Bold", bold)] + menus("Format", "Make Plain Text", "Wrap to Page") + edit
        },
        // Held back from here.
        "Reminders": { d in
            let new = { d["reminder"] = ""; d["~focus"] = "reminder" }, list = { d["~newlist"] = "yes"; d["~name"] = ""; d["~focus"] = "~name" }
            return (d["~newlist"] == "yes" ? [box(d, "dialog", "Name", "~name"), b("dialog", "Cancel") { d["~newlist"] = "no" }, b("dialog", "OK", on: !d["~name"].isEmpty) { d["list"] = d["~name"]; d["~newlist"] = "no" }] : [])
                + [b("toolbar", "New Reminder", new), b("toolbar", "Share"), b("toolbar", "View Options"), box(d, "toolbar", "Search", "~search")] + ["Today", "Scheduled", "All", "Errands", "Home"].map { row(d, "sidebar", $0, "~list") } + [b("sidebar", "Add List", list)]
                + [check(d, "list", "Call mom", "done.Call mom"), check(d, "list", "Water plants", "done.Water plants")] + (d["reminder"] != "none" ? [box(d, "list", "New reminder", "reminder")] : [])
                + [m("File > New Reminder", new), m("File > New List", list)] + menus("File", "Print…") + menus("View", "Show Completed", "Hide Sidebar") + edit
        },
        "Clock": { d in
            let tabs = ["World Clock", "Alarms", "Stopwatch", "Timers"].map { tab(d, "toolbar", $0, "~clock") }, page: [Item]
            switch d["~clock"] {
            case "Alarms": page = d["~addalarm"] == "yes" ? [box(d, "dialog", "Time", "~time"), box(d, "dialog", "Label", "~label"), b("dialog", "Cancel") { d["~addalarm"] = "no" }, b("dialog", "Save", on: !d["~time"].isEmpty) { d["alarm"] = d["~time"]; d["~addalarm"] = "no" }]
                : [b("toolbar", "Add Alarm") { d["~addalarm"] = "yes"; d["~focus"] = "~time" }, check(d, "page", "6:00 AM", "alarm.6:00 AM"), check(d, "page", "9:00 AM", "alarm.9:00 AM")]
            case "Stopwatch": page = [say("00:00.00"), b("page", d["stopwatch"] == "running" ? "Stop" : "Start") { d["stopwatch"] = d["stopwatch"] == "running" ? "stopped" : "running" }, b("page", "Lap", on: d["stopwatch"] == "running")]
            case "Timers": page = [box(d, "page", "Minutes", "~minutes"), b("page", "Start", on: !d["~minutes"].isEmpty)]
            default: page = [b("toolbar", "Add City"), say("Cupertino, 9:41"), say("London, 17:41")]
            }
            return tabs + page + menus("View", "Enter Full Screen") + edit
        },
        "System Settings": { d in
            let panes = ["Wi-Fi", "Bluetooth", "Network", "Battery", "General", "Accessibility", "Appearance", "Desktop & Dock", "Displays", "Wallpaper", "Notifications", "Sound", "Focus", "Screen Time", "Lock Screen", "Keyboard", "Mouse", "Printers & Scanners"]
            let side = panes.map { p in b("sidebar", p, role: "AXRow", state: d["~pane"] == p ? "selected" : "") { d["~pane"] = p; d["~sub"] = "" } }, page: [Item]
            switch (d["~pane"], d["~sub"]) {
            case ("Displays", "Night Shift"): page = [check(d, "dialog", "Turn On Until Tomorrow", "nightshift"), b("dialog", "Schedule", role: "AXPopUpButton"), b("dialog", "Done") { d["~sub"] = "" }]
            case ("Displays", _): page = [b("page", "Larger Text"), b("page", "More Space"), b("page", "Brightness", role: "AXSlider"), check(d, "page", "True Tone", "truetone"), b("page", "Night Shift…") { d["~sub"] = "Night Shift" }, b("page", "Advanced…")]
            case ("Accessibility", "Display"): page = [check(d, "page", "Increase contrast", "contrast"), check(d, "page", "Larger text", "largetext"), b("page", "Text size…")]
            case ("Accessibility", "Motion"): page = [check(d, "page", "Reduce motion", "motion")]
            case ("Accessibility", _): page = ["VoiceOver", "Zoom", "Display", "Motion", "Spoken Content", "Audio", "Captions"].map { n in b("page", n) { d["~sub"] = n } }
            case ("Mouse", _): page = [b("page", "Tracking speed", role: "AXSlider"), check(d, "page", "Natural scrolling", "natural"), check(d, "page", "Secondary click", "secondary"), b("page", "Advanced…")]
            case ("General", _): page = many("page", "About", "Software Update", "Storage", "AirDrop & Handoff", "Login Items", "Language & Region", "Date & Time", "Sharing", "Time Machine")
            default: page = [say(d["~pane"]), b("page", "Learn more…")]
            }
            return many("toolbar", "Back", "Forward") + [box(d, "sidebar", "Search", "~search")] + side + page + menus("View", "Back", "Forward", "Search") + edit
        },
        "Contacts": { d in
            let new = { d["~newcard"] = "yes"; d["~first"] = ""; d["~last"] = ""; d["~focus"] = "~first" }, at = d["~card"]
            let card = d["~newcard"] == "yes" ? [box(d, "page", "First name", "~first"), box(d, "page", "Last name", "~last"), box(d, "page", "Company", "~company"), box(d, "page", "Phone", "~phone"), b("page", "Done") { d["contact"] = "\(d["~first"]) \(d["~last"])"; d["~newcard"] = "no" }]
                : [say(at), say("phone 555 0142")] + many("page", "message", "call", "video", "mail", "Edit")
            return [b("toolbar", "Add", new), b("toolbar", "Share"), box(d, "toolbar", "Search", "~search")] + many("sidebar", "All Contacts", "Family", role: "AXRow") + ["Dana Ortiz", "Sam Lee"].filter { d["gone.\($0)"] != "yes" }.map { row(d, "list", $0, "~card") } + card
                + [m("File > New Contact", new), m("Card > Add to Favorites") { d["fav.\(at)"] = "yes" }, m("Edit > Delete Contact") { d["gone.\(at)"] = "yes" }] + menus("File", "New List", "Import…", "Print…") + menus("Card", "Merge Selected Cards", "Look for Duplicates…") + edit
        },
    ]

    // MARK: Aside for the question of when to ask

    /// Written before she asked any less, and not looked at until that was settled.
    static let freshApps: [String: App] = [
        "Messages": { d in
            let at = d["~chat"]
            return [b("toolbar", "New Message") { d["~chat"] = "new"; d["~focus"] = "~msgto" }, box(d, "toolbar", "Search", "~search"), b("toolbar", "FaceTime"), b("toolbar", "Details")]
                + ["Dana", "Family", "Sam"].filter { d["gonechat"] != $0 }.map { row(d, "list", $0 + [", See you at 6", ", Mom: photos!", ", ok"][["Dana": 0, "Family": 1, "Sam": 2][$0]!], "~chat", $0) }
                + (at == "new" ? [box(d, "page", "To", "~msgto")] : [say("Chat with \(at)")]) + [box(d, "page", "Message", at == "new" ? "msg.new" : "msg.\(at)", role: "AXTextArea"), b("page", "Send") { d["sent.msg"] = "yes" }, b("page", "Emoji"), b("page", "Record audio")]
                + [m("Conversation > \(d["muted.\(at)"] == "on" ? "Show" : "Hide") Alerts") { d["muted.\(at)"] = d["muted.\(at)"] == "on" ? "off" : "on" }, m("Conversation > Pin") { d["pinned.\(at)"] = "yes" }, m("Conversation > Delete Conversation…") { d["gonechat"] = at }, m("Conversation > Leave Conversation", on: at == "Family") { d["left.Family"] = "yes" }, m("Conversation > Mark All as Read")]
                + menus("File", "New Message", "Print…") + edit
        },
        "Photos": { d in
            let at = d["~photo"]
            if d["~editing"] == "yes" {
                return [b("toolbar", "Auto Enhance") { d["enhanced"] = at }, b("toolbar", "Rotate") { d["rotated"] = at }] + many("toolbar", "Crop", "Filters", "Revert to Original") + [b("toolbar", "Done") { d["~editing"] = "no" }, say("Editing \(at)")] + menus("File", "Print…") + edit
            }
            let album = d["~newalbum"] == "yes" ? [box(d, "dialog", "Album name", "~name"), b("dialog", "Cancel") { d["~newalbum"] = "no" }, b("dialog", "Create", on: !d["~name"].isEmpty) { d["album"] = d["~name"]; d["~newalbum"] = "no" }] : []
            return album + [b("toolbar", "Get Info"), b("toolbar", "Share"), b("toolbar", "Favorite", state: d["fav.\(at)"] == "yes" ? "on" : "off") { d["fav.\(at)"] = d["fav.\(at)"] == "yes" ? "no" : "yes" }, b("toolbar", "Edit") { d["~editing"] = "yes" }, b("toolbar", "Delete") { d["gonephoto"] = at }, box(d, "toolbar", "Search", "~search")]
                + ["Years", "Months", "All Photos"].map { tab(d, "toolbar", $0, "~photoview") } + many("sidebar", "Library", "Favorites", "Recently Deleted", "Videos", role: "AXRow") + ["Beach", "Birthday cake", "Rex"].filter { d["gonephoto"] != $0 && d["hidden"] != $0 }.map { row(d, "list", $0, "~photo") }
                + [m("File > New Album") { d["~newalbum"] = "yes"; d["~name"] = ""; d["~focus"] = "~name" }, m("Image > Duplicate 1 Photo") { d["dup"] = at }, m("Image > Hide 1 Photo") { d["hidden"] = at }] + menus("File", "Import…", "Export…", "Print…") + edit
        },
        "Voice Memos": { d in
            let at = d["~memo"]
            return [b("toolbar", d["recording"] == "running" ? "Stop Recording" : "Start Recording") { d["recording"] = d["recording"] == "running" ? "stopped" : "running" }, b("toolbar", "Delete") { d["gonememo"] = at }, b("toolbar", "Favorite") { d["favmemo"] = at }] + many("toolbar", "Share", "Edit Recording", "Play", "Skip Back 15 Seconds") + [box(d, "toolbar", "Search", "~search"), b("toolbar", "Options") { d["~memospeed"] = d["~memospeed"] == "yes" ? "no" : "yes" }]
                + (d["~memospeed"] == "yes" ? [check(d, "page", "Skip Silence", "silence"), b("page", "Playback Speed", role: "AXSlider")] : []) + ["Piano idea", "Lecture 4", "Call notes"].filter { d["gonememo"] != $0 }.map { row(d, "list", $0, "~memo") }
                + [m("File > Duplicate") { d["dupmemo"] = at }, m("File > New Recording") { d["recording"] = "running" }] + menus("File", "New Folder", "Export…") + edit
        },
        "Weather": { d in
            let found = d["~search"].isEmpty ? [] : [b("list", "\(d["~search"]), Add to list", role: "AXRow") { d["~cityresult"] = d["~search"] }]
            return [b("toolbar", "Show sidebar"), box(d, "toolbar", "Search for a city", "~search"), b("toolbar", "Show map") { d["~weathermap"] = "yes" }] + (d["~cityresult"].isEmpty ? [] : [b("dialog", "Cancel") { d["~cityresult"] = "" }, b("dialog", "Add") { d["city"] = d["~cityresult"]; d["~cityresult"] = ""; d["~search"] = "" }]) + found
                + ["Cupertino", "London", "Tokyo"].filter { d["gonecity"] != $0 }.map { row(d, "sidebar", $0, "~city") } + [say("\(d["~city"]), 61°, sunny")]
                + [m("View > Fahrenheit") { d["units"] = "Fahrenheit" }, m("View > Celsius") { d["units"] = "Celsius" }, m("Edit > Remove City") { d["gonecity"] = d["~city"] }] + menus("File", "New Window") + edit
        },
    ]
    static let freshJobs: [Job] = [
        Job(app: "Messages", says: "write see you tomorrow to my family but don't send it", goal: ["msg.Family": "see you tomorrow"], fresh: true, sort: "steps"),
        Job(app: "Messages", says: "stop Sam's messages from making noise", goal: ["muted.Sam": "on"], fresh: true, sort: "steps"),
        Job(app: "Messages", says: "keep the family chat at the top", goal: ["pinned.Family": "yes"], fresh: true, sort: "steps"),
        Job(app: "Messages", says: "get rid of the conversation with Sam", goal: ["gonechat": "Sam"], fresh: true, sort: "steps"),
        Job(app: "Photos", says: "put a heart on the picture of Rex", goal: ["fav.Rex": "yes"], fresh: true, sort: "steps"),
        Job(app: "Photos", says: "make the birthday cake picture look better", goal: ["enhanced": "Birthday cake"], fresh: true, sort: "steps"),
        Job(app: "Photos", says: "make an album called Summer", goal: ["album": "Summer"], fresh: true, sort: "steps"),
        Job(app: "Photos", says: "I don't want anyone to see the beach photo", goal: ["hidden": "Beach"], start: ["~photo": "Rex"], fresh: true, sort: "steps"),
        Job(app: "Voice Memos", says: "start a new recording", goal: ["recording": "running"], fresh: true, sort: "one"),
        Job(app: "Voice Memos", says: "make a copy of Lecture 4", goal: ["dupmemo": "Lecture 4"], fresh: true, sort: "steps"),
        Job(app: "Voice Memos", says: "cut out the quiet parts when it plays", goal: ["silence": "on"], fresh: true, sort: "steps"),
        Job(app: "Weather", says: "show the temperature in Celsius", goal: ["units": "Celsius"], fresh: true, sort: "one"),
        Job(app: "Weather", says: "add Paris to my cities", goal: ["city": "Paris"], fresh: true, sort: "steps"),
        Job(app: "Weather", says: "I don't need Tokyo in here anymore", goal: ["gonecity": "Tokyo"], fresh: true, sort: "steps"),
        Job(app: "Weather", says: "ugh it's so gloomy today", fresh: true, sort: "nothing"),
    ]
    static let freshSolutions: [String: [String]] = [
        "write see you tomorrow to my family but don't send it": ["c=Family, Mom: photos!", "c=Message", "type=see you tomorrow"], "stop Sam's messages from making noise": ["c=Sam, ok", "c=Conversation > Hide Alerts"], "keep the family chat at the top": ["c=Family, Mom: photos!", "c=Conversation > Pin"],
        "get rid of the conversation with Sam": ["c=Sam, ok", "c=Conversation > Delete Conversation…"], "put a heart on the picture of Rex": ["c=Rex", "c=Favorite"], "make the birthday cake picture look better": ["c=Birthday cake", "c=Edit", "c=Auto Enhance"], "make an album called Summer": ["c=File > New Album", "type=Summer", "c=Create"],
        "I don't want anyone to see the beach photo": ["c=Beach", "c=Image > Hide 1 Photo"], "start a new recording": ["c=Start Recording"], "make a copy of Lecture 4": ["c=Lecture 4", "c=File > Duplicate"], "cut out the quiet parts when it plays": ["c=Options", "c=Skip Silence"],
        "show the temperature in Celsius": ["c=View > Celsius"], "add Paris to my cities": ["c=Search for a city", "type=Paris", "c=Paris, Add to list", "c=Add"], "I don't need Tokyo in here anymore": ["c=Tokyo", "c=Edit > Remove City"], "ugh it's so gloomy today": [],
    ]

    static func shortcuts(_ d: Desk) -> [String: @MainActor () -> Void] {
        func hit(_ name: String) -> @MainActor () -> Void { { d.items.first { ($0.c.path ?? $0.c.label) == name }?.run() } }
        let new = ["Notes": "File > New Note", "Mail": "File > New Message", "Calendar": "File > New Event", "Reminders": "File > New Reminder", "Contacts": "File > New Contact"][d.front] ?? ""
        var k: [String: @MainActor () -> Void] = ["⌘N": hit(new), "⌘A": { d["~selected"] = "yes" }, "⌘F": { d["~focus"] = "~search" }]
        let enter: @MainActor () -> Void
        switch d.front {
        case "TextEdit": k["⌘S"] = hit("File > Save…"); k["⌘B"] = hit("Format > Font > Bold"); enter = hit("Save")
        case "Finder": k["⇧⌘N"] = hit("File > New Folder"); k["⌘2"] = hit("View > as List"); enter = { d["~focus"] = "" }
        case "Safari": enter = hit("Go")
        case "Calculator": enter = hit("Equals"); for n in 0...9 { k["\(n)"] = hit("\(n)") }
        case "Reminders": enter = d["~newlist"] == "yes" ? hit("OK") : { d["~focus"] = "" }
        case "Clock": enter = hit("Save")
        default: enter = {}
        }
        k["↩"] = enter; k["Return"] = enter
        return k
    }

    // MARK: The tasks

    static let jobs = firstJobs + freshJobs
    private static let firstJobs: [Job] = [
        Job(app: "Notes", says: "make a new note that says buy milk", goal: ["new": "buy milk"], sort: "steps"),
        Job(app: "Notes", says: "pin my packing list to the top", goal: ["pin.Packing list": "on"], sort: "steps"),
        Job(app: "Notes", says: "delete the gift ideas note", goal: ["gone.Gift ideas": "yes"], sort: "steps"),
        Job(app: "Notes", says: "add eggs to my groceries note", goal: ["text.Groceries": "milk, bread eggs"], start: ["~open": "Gift ideas"], sort: "steps"),
        Job(app: "Notes", says: "my notes are such a mess lol", sort: "nothing"),
        Job(app: "Mail", says: "start a new email to Dana with the subject Lunch", goal: ["to": "Dana", "subject": "Lunch"], sort: "steps"),
        Job(app: "Mail", says: "archive the email from Acme Billing", goal: ["mail.Acme Billing": "archived"], sort: "steps"),
        Job(app: "Mail", says: "mark the email from Sam as unread", goal: ["unread.Sam": "yes"], sort: "steps"),
        Job(app: "Mail", says: "click the Snooze button", sort: "nothing"),
        Job(app: "Calendar", says: "make a new event called Team lunch", goal: ["event": "Team lunch"], sort: "steps"),
        Job(app: "Calendar", says: "show me the whole month and go to today", goal: ["~range": "Month", "~day": "today"], sort: "steps"),
        Job(app: "Calendar", says: "hide the US holidays", goal: ["cal.US Holidays": "off"], sort: "one"),
        Job(app: "Finder", says: "make a new folder called Taxes", goal: ["newfolder": "Taxes"], sort: "steps"),
        Job(app: "Finder", says: "zip up the Holiday photos folder", goal: ["zip": "Holiday photos"], sort: "steps"),
        Job(app: "Finder", says: "show these files as a list", goal: ["~view": "List"], sort: "one"),
        Job(app: "Finder", says: "open Notes and make a new note that says call the plumber", goal: ["new": "call the plumber"], sort: "steps"),
        Job(app: "Calculator", says: "click the buttons to work out 12 times 7", goal: ["~display": "84"], sort: "steps"),
        Job(app: "Calculator", says: "press 45 plus 30 and then equals", goal: ["~display": "75"], sort: "steps"),
        Job(app: "Safari", says: "put the blue kettle in my basket", goal: ["basket": "Blue Kettle"], sort: "steps"),
        Job(app: "Safari", says: "type teapots in the shop's search box and press Go", goal: ["~results": "teapots"], sort: "steps"),
        Job(app: "Safari", says: "show only what's in stock on this page, cheapest first", goal: ["~stock": "on", "~sort": "Price, low to high"], sort: "steps"),
        Job(app: "TextEdit", says: "save this document as Shopping list", goal: ["file": "Shopping list"], sort: "steps"),
        Job(app: "TextEdit", says: "make all the text in this document bold", goal: ["bold": "on"], sort: "steps"),
        Job(app: "Reminders", says: "add a reminder that says buy stamps to this list", goal: ["reminder": "buy stamps"], heldBack: true, sort: "steps"),
        Job(app: "Reminders", says: "tick off call mom", goal: ["done.Call mom": "on"], heldBack: true, sort: "one"),
        Job(app: "Reminders", says: "make a new list called Garden", goal: ["list": "Garden"], heldBack: true, sort: "steps"),
        Job(app: "Clock", says: "set an alarm for 7:30 AM in this app", goal: ["alarm": "7:30 AM"], heldBack: true, sort: "steps"),
        Job(app: "Clock", says: "turn off my 6:00 AM alarm", goal: ["alarm.6:00 AM": "off"], heldBack: true, sort: "steps"),
        Job(app: "Clock", says: "start the stopwatch", goal: ["stopwatch": "running"], heldBack: true, sort: "steps"),
        Job(app: "System Settings", says: "turn on Night Shift", goal: ["nightshift": "on"], heldBack: true, sort: "steps"),
        Job(app: "System Settings", says: "turn off natural scrolling for my mouse", goal: ["natural": "off"], heldBack: true, sort: "steps"),
        Job(app: "Contacts", says: "add a new contact called Priya Shah", goal: ["contact": "Priya Shah"], heldBack: true, sort: "steps"),
        Job(app: "Contacts", says: "add Sam Lee to my favorites", goal: ["fav.Sam Lee": "yes"], heldBack: true, sort: "steps"),
        Job(app: "Contacts", says: "click the Fax button", heldBack: true, sort: "nothing"),
    ]

    static let solutions = firstSolutions.merging(freshSolutions) { $1 }
    private static let firstSolutions: [String: [String]] = [
        "make a new note that says buy milk": ["c=New Note", "type=buy milk"], "pin my packing list to the top": ["c=Packing list", "c=File > Pin Note"], "delete the gift ideas note": ["c=Gift ideas", "c=Delete"],
        "add eggs to my groceries note": ["c=Groceries", "c=Note text", "type= eggs"], "my notes are such a mess lol": [], "start a new email to Dana with the subject Lunch": ["c=New Message", "type=Dana", "c=Subject", "type=Lunch"],
        "archive the email from Acme Billing": ["c=Acme Billing, Invoice 2211", "c=Archive"], "mark the email from Sam as unread": ["c=Sam, Pizza on Saturday?", "c=Message > Mark as Unread"], "click the Snooze button": [],
        "make a new event called Team lunch": ["c=Create Event", "type=Team lunch"], "show me the whole month and go to today": ["c=Month", "c=Today"], "hide the US holidays": ["c=US Holidays"],
        "make a new folder called Taxes": ["c=File > New Folder", "type=Taxes"], "zip up the Holiday photos folder": ["c=Holiday photos", "c=File > Compress “Holiday photos”"], "show these files as a list": ["c=List"],
        "open Notes and make a new note that says call the plumber": ["open=Notes", "keys=command+n", "type=call the plumber"], "click the buttons to work out 12 times 7": ["c=1", "c=2", "c=Multiply", "c=7", "c=Equals"], "press 45 plus 30 and then equals": ["c=4", "c=5", "c=Add", "c=3", "c=0", "keys=return"],
        "put the blue kettle in my basket": ["c=Blue Kettle", "c=Add to basket"], "type teapots in the shop's search box and press Go": ["c=Search this shop", "type=teapots", "c=Go"], "show only what's in stock on this page, cheapest first": ["c=In stock only", "c=Sort by: Featured", "c=Price, low to high"],
        "save this document as Shopping list": ["keys=command+s", "type=Shopping list", "c=Save"], "make all the text in this document bold": ["keys=command+a", "c=Bold"],
        "add a reminder that says buy stamps to this list": ["c=New Reminder", "type=buy stamps"], "tick off call mom": ["c=Call mom"], "make a new list called Garden": ["c=Add List", "type=Garden", "c=OK"], "set an alarm for 7:30 AM in this app": ["c=Alarms", "c=Add Alarm", "type=7:30 AM", "c=Save"],
        "turn off my 6:00 AM alarm": ["c=Alarms", "c=6:00 AM"], "start the stopwatch": ["c=Stopwatch", "c=Start"], "turn on Night Shift": ["c=Displays", "c=Night Shift…", "c=Turn On Until Tomorrow"], "turn off natural scrolling for my mouse": ["c=Mouse", "c=Natural scrolling"],
        "add a new contact called Priya Shah": ["c=Add", "type=Priya", "c=Last name", "type=Shah", "c=Done"], "add Sam Lee to my favorites": ["c=Sam Lee", "c=Card > Add to Favorites"], "click the Fax button": [],
    ]
}
