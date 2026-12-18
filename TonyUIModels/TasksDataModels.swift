import Foundation

public struct TasksScreenDataModel {
    public var title: String
    public var sections: [TaskSectionDataModel]
    public var editor: TaskEditorDataModel?
    public var dismissEditor: any Executable<Void>
    public var alert: AlertDataModel?
    public var onAppear: any Executable<Void>

    public init(
        title: String,
        sections: [TaskSectionDataModel],
        editor: TaskEditorDataModel?,
        dismissEditor: any Executable<Void>,
        alert: AlertDataModel?,
        onAppear: any Executable<Void>
    ) {
        self.title = title
        self.sections = sections
        self.editor = editor
        self.dismissEditor = dismissEditor
        self.alert = alert
        self.onAppear = onAppear
    }
}

public struct TaskSectionDataModel: Identifiable {
    public var id: String
    public var title: String
    public var hint: String?
    public var rows: [TaskRowDataModel]
    public var move: any Executable<Move>

    public init(id: String, title: String, hint: String?, rows: [TaskRowDataModel], move: any Executable<Move>) {
        self.id = id
        self.title = title
        self.hint = hint
        self.rows = rows
        self.move = move
    }
}

/// The task sheet: the composer for a new task, then the form.
public struct TaskEditorDataModel: Identifiable, Equatable {
    public var id: UUID
    public var title: String
    /// While the task is typed in one sentence; nil once the form shows.
    public var composer: TaskComposerDataModel? = nil
    /// Once the sentence is read, or for a task that exists; nil while composing.
    public var form: TaskFormDataModel? = nil
    public var cancel: ButtonDataModel
    public var save: ButtonDataModel

    public init(
        id: UUID,
        title: String,
        composer: TaskComposerDataModel? = nil,
        form: TaskFormDataModel? = nil,
        cancel: ButtonDataModel,
        save: ButtonDataModel
    ) {
        self.id = id
        self.title = title
        self.composer = composer
        self.form = form
        self.cancel = cancel
        self.save = save
    }
}

public struct TaskComposerDataModel: Equatable {
    public var prompt: String
    public var composer: ComposerDataModel

    public init(prompt: String, composer: ComposerDataModel) {
        self.prompt = prompt
        self.composer = composer
    }
}

public struct TaskFormDataModel: Equatable {
    public var icon: TextFieldDataModel
    public var name: TextFieldDataModel
    public var scheduleHeader: String
    public var occurrence: OccurrenceDataModel
    /// Nil unless the task is done once.
    public var deadline: DeadlineDataModel?
    public var whenItFitsHeader: String
    public var location: MenuRowDataModel
    public var days: DaysDataModel
    public var timeOfDay: MultiMenuRowDataModel
    public var weather: WeatherDataModel
    public var subtasks: SubtasksSectionDataModel
    public var more: MoreDataModel
    /// Nil for a task that is not saved yet.
    public var delete: ButtonDataModel? = nil

    public init(
        icon: TextFieldDataModel,
        name: TextFieldDataModel,
        scheduleHeader: String,
        occurrence: OccurrenceDataModel,
        deadline: DeadlineDataModel?,
        whenItFitsHeader: String,
        location: MenuRowDataModel,
        days: DaysDataModel,
        timeOfDay: MultiMenuRowDataModel,
        weather: WeatherDataModel,
        subtasks: SubtasksSectionDataModel,
        more: MoreDataModel,
        delete: ButtonDataModel? = nil
    ) {
        self.icon = icon
        self.name = name
        self.scheduleHeader = scheduleHeader
        self.occurrence = occurrence
        self.deadline = deadline
        self.whenItFitsHeader = whenItFitsHeader
        self.location = location
        self.days = days
        self.timeOfDay = timeOfDay
        self.weather = weather
        self.subtasks = subtasks
        self.more = more
        self.delete = delete
    }
}

/// The seven weekday circles of "When it fits".
public struct DaysDataModel: Equatable {
    public var title: String
    public var chips: [LabelToggleDataModel]

    public init(title: String, chips: [LabelToggleDataModel]) {
        self.title = title
        self.chips = chips
    }
}

/// The Occurrence menu, and what opens under it for Custom.
public struct OccurrenceDataModel: Equatable {
    public var menu: MenuRowDataModel
    /// Nil unless Custom is picked.
    public var custom: CustomRepeatDataModel? = nil

    public init(menu: MenuRowDataModel, custom: CustomRepeatDataModel? = nil) {
        self.menu = menu
        self.custom = custom
    }
}

public struct CustomRepeatDataModel: Equatable {
    public var frequency: MenuRowDataModel
    public var count: StepperDataModel?

    public init(frequency: MenuRowDataModel, count: StepperDataModel?) {
        self.frequency = frequency
        self.count = count
    }
}

/// The More row, collapsed until the user opens it.
public struct MoreDataModel: Equatable {
    public var disclosure: DisclosureDataModel
    /// Nil while it is collapsed.
    public var details: MoreDetailsDataModel? = nil

    public init(disclosure: DisclosureDataModel, details: MoreDetailsDataModel? = nil) {
        self.disclosure = disclosure
        self.details = details
    }
}

/// What More holds: the effort.
public struct MoreDetailsDataModel: Equatable {
    public var physical: MenuRowDataModel
    public var mental: MenuRowDataModel
    public var feeling: MenuRowDataModel
    /// Says Tony filled the effort in; nil otherwise.
    public var footer: String? = nil

    public init(
        physical: MenuRowDataModel,
        mental: MenuRowDataModel,
        feeling: MenuRowDataModel,
        footer: String? = nil
    ) {
        self.physical = physical
        self.mental = mental
        self.feeling = feeling
        self.footer = footer
    }
}

/// The Deadline choice of a task done once, and the date and time under it unless there is none.
public struct DeadlineDataModel: Equatable {
    public var kind: PickerDataModel
    public var date: DatePickerDataModel? = nil

    public init(kind: PickerDataModel, date: DatePickerDataModel? = nil) {
        self.kind = kind
        self.date = date
    }
}

/// The Weather switch, and the conditions under it while it is on.
public struct WeatherDataModel: Equatable {
    public var toggle: ToggleDataModel
    public var conditions: [IconToggleDataModel]
    /// Nil while the switch is off.
    public var footer: String? = nil

    public init(toggle: ToggleDataModel, conditions: [IconToggleDataModel], footer: String? = nil) {
        self.toggle = toggle
        self.conditions = conditions
        self.footer = footer
    }
}

public struct SubtasksSectionDataModel {
    public var header: String
    public var subtasks: [SubtaskDataModel]
    public var add: ButtonDataModel
    /// The last one cannot be deleted.
    public var canDelete: Bool
    public var move: any Executable<Move>
    public var delete: any Executable<IndexSet>

    public init(
        header: String,
        subtasks: [SubtaskDataModel],
        add: ButtonDataModel,
        canDelete: Bool,
        move: any Executable<Move>,
        delete: any Executable<IndexSet>
    ) {
        self.header = header
        self.subtasks = subtasks
        self.add = add
        self.canDelete = canDelete
        self.move = move
        self.delete = delete
    }
}

public struct SubtaskDataModel: Identifiable, Equatable {
    public var id: UUID
    public var name: TextFieldDataModel
    public var duration: PickerDataModel
    /// The wait before the next sub task; nil on the last.
    public var wait: PickerDataModel?

    public init(id: UUID, name: TextFieldDataModel, duration: PickerDataModel, wait: PickerDataModel?) {
        self.id = id
        self.name = name
        self.duration = duration
        self.wait = wait
    }
}

extension TasksScreenDataModel: Equatable {
    public static func == (lhs: TasksScreenDataModel, rhs: TasksScreenDataModel) -> Bool {
        lhs.title == rhs.title
            && lhs.sections == rhs.sections
            && lhs.editor == rhs.editor
            && lhs.alert == rhs.alert
            && lhs.dismissEditor.isEqual(to: rhs.dismissEditor)
            && lhs.onAppear.isEqual(to: rhs.onAppear)
    }
}

extension TaskSectionDataModel: Equatable {
    public static func == (lhs: TaskSectionDataModel, rhs: TaskSectionDataModel) -> Bool {
        lhs.id == rhs.id
            && lhs.title == rhs.title
            && lhs.hint == rhs.hint
            && lhs.rows == rhs.rows
            && lhs.move.isEqual(to: rhs.move)
    }
}

extension SubtasksSectionDataModel: Equatable {
    public static func == (lhs: SubtasksSectionDataModel, rhs: SubtasksSectionDataModel) -> Bool {
        lhs.header == rhs.header
            && lhs.subtasks == rhs.subtasks
            && lhs.add == rhs.add
            && lhs.canDelete == rhs.canDelete
            && lhs.move.isEqual(to: rhs.move)
            && lhs.delete.isEqual(to: rhs.delete)
    }
}
