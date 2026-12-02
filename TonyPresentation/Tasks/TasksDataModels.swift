import Foundation
import MemberwiseInit
import TonyUIModels

@MemberwiseInit(.public)
public struct TasksScreenDataModel {
    public var title: String
    public var sections: [TaskSectionDataModel]
    public var editor: TaskEditorDataModel?
    public var dismissEditor: any Executable<Void>
    public var alert: AlertDataModel?
    public var onAppear: any Executable<Void>
}

@MemberwiseInit(.public)
public struct TaskSectionDataModel: Identifiable {
    public var id: String
    public var title: String
    public var hint: String?
    public var rows: [TaskRowDataModel]
    public var move: any Executable<Move>
}

/// The task sheet: the composer for a new task, then the form.
@MemberwiseInit(.public)
public struct TaskEditorDataModel: Identifiable, Equatable {
    public var id: UUID
    public var title: String
    /// While the task is typed in one sentence; nil once the form shows.
    public var composer: TaskComposerDataModel? = nil
    /// Once the sentence is read, or for a task that exists; nil while composing.
    public var form: TaskFormDataModel? = nil
    public var cancel: ButtonDataModel
    public var save: ButtonDataModel
}

@MemberwiseInit(.public)
public struct TaskComposerDataModel: Equatable {
    public var prompt: String
    public var composer: ComposerDataModel
}

@MemberwiseInit(.public)
public struct TaskFormDataModel: Equatable {
    public var icon: TextFieldDataModel
    public var name: TextFieldDataModel
    public var scheduleHeader: String
    public var type: MenuRowDataModel
    /// Nil for a goal.
    public var repeats: RepeatsDataModel?
    /// Nil unless the task is a goal.
    public var goal: GoalDataModel? = nil
    /// Nil unless the task is a task that repeats never.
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
}

/// The Target stepper and the Frequency menu of a goal.
@MemberwiseInit(.public)
public struct GoalDataModel: Equatable {
    public var target: StepperDataModel
    public var frequency: MenuRowDataModel
}

/// The seven weekday circles of "When it fits".
@MemberwiseInit(.public)
public struct DaysDataModel: Equatable {
    public var title: String
    public var chips: [LabelToggleDataModel]
}

/// The Repeats menu, and what opens under it for some of its choices.
@MemberwiseInit(.public)
public struct RepeatsDataModel: Equatable {
    public var menu: MenuRowDataModel
    /// The "Target" row; nil unless the task is a number of times a week.
    public var target: StepperDataModel? = nil
    /// Nil unless Custom is picked.
    public var custom: CustomRepeatDataModel? = nil
}

@MemberwiseInit(.public)
public struct CustomRepeatDataModel: Equatable {
    public var frequency: MenuRowDataModel
    /// Nil once weekdays are picked: they repeat every week.
    public var count: StepperDataModel?
    /// One chip per weekday for a weekly frequency; empty otherwise.
    public var weekdays: [LabelToggleDataModel]
}

/// The Counted from row, and the start of a fixed schedule under it.
@MemberwiseInit(.public)
public struct CountedFromDataModel: Equatable {
    public var menu: MenuRowDataModel
    /// Nil unless the task is on a fixed schedule.
    public var start: DatePickerDataModel? = nil
}

/// The More row, collapsed until the user opens it.
@MemberwiseInit(.public)
public struct MoreDataModel: Equatable {
    public var disclosure: DisclosureDataModel
    /// Nil while it is collapsed.
    public var details: MoreDetailsDataModel? = nil
}

/// What More holds: Counted from and the effort.
@MemberwiseInit(.public)
public struct MoreDetailsDataModel: Equatable {
    /// Nil unless the task repeats at an interval.
    public var countedFrom: CountedFromDataModel? = nil
    public var physical: MenuRowDataModel
    public var mental: MenuRowDataModel
    public var feeling: MenuRowDataModel
    /// Says Tony filled the effort in; nil otherwise.
    public var footer: String? = nil
}

/// The Deadline switch, with the date on its row, and the calendar under it while it is on.
@MemberwiseInit(.public)
public struct DeadlineDataModel: Equatable {
    public var toggle: ToggleDataModel
    public var date: DatePickerDataModel? = nil
}

/// The Weather switch, and the conditions under it while it is on.
@MemberwiseInit(.public)
public struct WeatherDataModel: Equatable {
    public var toggle: ToggleDataModel
    public var conditions: [IconToggleDataModel]
    /// Nil while the switch is off.
    public var footer: String? = nil
}

@MemberwiseInit(.public)
public struct SubtasksSectionDataModel {
    public var header: String
    public var subtasks: [SubtaskDataModel]
    public var add: ButtonDataModel
    /// The last one cannot be deleted.
    public var canDelete: Bool
    public var move: any Executable<Move>
    public var delete: any Executable<IndexSet>
}

@MemberwiseInit(.public)
public struct SubtaskDataModel: Identifiable, Equatable {
    public var id: UUID
    public var name: TextFieldDataModel
    public var duration: PickerDataModel
    /// The wait before the next sub task; nil on the last.
    public var wait: PickerDataModel?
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
