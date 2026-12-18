import Foundation

/// The usual week in a few lines, with the button that opens its form.
public struct RoutineCardDataModel: Equatable {
    public var title: String
    public var edit: ButtonDataModel
    public var lines: [String]

    public init(title: String, edit: ButtonDataModel, lines: [String]) {
        self.title = title
        self.edit = edit
        self.lines = lines
    }
}

/// The form for the name and the usual week.
public struct RoutineEditorDataModel: Identifiable, Equatable {
    public struct Day: Identifiable, Equatable {
        public var id: String
        public var picker: PickerDataModel

        public init(id: String, picker: PickerDataModel) {
            self.id = id
            self.picker = picker
        }
    }

    public let id = "routine"
    public var title: String
    public var name: TextFieldDataModel
    /// Where the week is described in plain words. Return reads it and fills the form.
    public var description: TextFieldDataModel
    /// What happened to the description; nil before one is read.
    public var descriptionFooter: String?
    public var daysHeader: String
    public var days: [Day]
    public var workHeader: String
    public var workStart: TimePickerDataModel
    public var workEnd: TimePickerDataModel
    /// Says what is wrong with the work hours; nil when they are fine.
    public var workFooter: String?
    public var lunchHeader: String
    public var lunchStart: TimePickerDataModel
    public var lunchEnd: TimePickerDataModel
    /// Says what is wrong with the lunch break; nil when it is fine.
    public var lunchFooter: String?
    public var sleepHeader: String
    public var wakeTime: TimePickerDataModel
    public var bedtime: TimePickerDataModel
    public var cancel: ButtonDataModel
    public var save: ButtonDataModel

    public init(
        title: String,
        name: TextFieldDataModel,
        description: TextFieldDataModel,
        descriptionFooter: String?,
        daysHeader: String,
        days: [Day],
        workHeader: String,
        workStart: TimePickerDataModel,
        workEnd: TimePickerDataModel,
        workFooter: String?,
        lunchHeader: String,
        lunchStart: TimePickerDataModel,
        lunchEnd: TimePickerDataModel,
        lunchFooter: String?,
        sleepHeader: String,
        wakeTime: TimePickerDataModel,
        bedtime: TimePickerDataModel,
        cancel: ButtonDataModel,
        save: ButtonDataModel
    ) {
        self.title = title
        self.name = name
        self.description = description
        self.descriptionFooter = descriptionFooter
        self.daysHeader = daysHeader
        self.days = days
        self.workHeader = workHeader
        self.workStart = workStart
        self.workEnd = workEnd
        self.workFooter = workFooter
        self.lunchHeader = lunchHeader
        self.lunchStart = lunchStart
        self.lunchEnd = lunchEnd
        self.lunchFooter = lunchFooter
        self.sleepHeader = sleepHeader
        self.wakeTime = wakeTime
        self.bedtime = bedtime
        self.cancel = cancel
        self.save = save
    }
}
