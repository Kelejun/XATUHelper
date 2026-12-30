#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
build_dir=$(mktemp -d /tmp/xatu-regressions.XXXXXX)
trap 'rm -rf "$build_dir"' EXIT
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Services/CachePolicy.swift XatuHelper/Models/Grade.swift \
  tests/AcademicRefreshPolicyTests.swift -o "$build_dir/academic"
"$build_dir/academic"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift XatuHelper/Models/Grade.swift \
  XatuHelper/Models/Exam.swift XatuHelper/Models/Plan.swift XatuHelper/Models/PlanCatalog.swift \
  XatuHelper/Services/TimetableParser.swift XatuHelper/Services/EamsService.swift \
  XatuHelper/Services/WidgetSnapshot.swift XatuHelper/Services/GradeStore.swift \
  XatuHelper/Services/LocalJSONFile.swift tests/RepositoryRegressionTests.swift \
  -o "$build_dir/repository"
"$build_dir/repository"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/ElectricityRecord.swift XatuHelper/Models/Dorm.swift \
  XatuHelper/Services/WidgetSnapshot.swift Shared/WatchSnapshot.swift \
  tests/ElectricityUsageTests.swift \
  -o "$build_dir/electricity"
"$build_dir/electricity"
swiftc -module-cache-path "$build_dir/modules" \
  Shared/WatchSnapshot.swift Shared/WatchCourseProgress.swift Shared/CourseActivitySlot.swift tests/WatchHomeTests.swift -o "$build_dir/watch-home"
"$build_dir/watch-home"
swiftc -module-cache-path "$build_dir/modules" \
  Shared/WatchSnapshot.swift Shared/WatchCourseProgress.swift Shared/CourseActivitySlot.swift \
  XatuHelper/Models/Course.swift XatuHelper/Models/Exam.swift XatuHelper/Models/ReminderPreviewData.swift \
  tests/ReminderPreviewTests.swift -o "$build_dir/reminder-preview"
"$build_dir/reminder-preview"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift XatuHelper/Models/Exam.swift \
  XatuHelper/Services/WidgetSnapshot.swift tests/ExamDisplayTests.swift \
  -o "$build_dir/exam-display"
"$build_dir/exam-display"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift XatuHelper/Models/Exam.swift \
  XatuHelper/Models/TimetableEdit.swift XatuHelper/Models/PeriodSchedule.swift \
  XatuHelper/Intents/ShortcutDataReader.swift tests/ShortcutScheduleTests.swift \
  -o "$build_dir/shortcut-schedule"
"$build_dir/shortcut-schedule"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift XatuHelper/Models/Exam.swift \
  XatuHelper/Models/PeriodSchedule.swift \
  XatuHelper/Services/CalendarSchedulePlanner.swift \
  tests/CalendarSyncTests.swift \
  -o "$build_dir/calendar-sync"
"$build_dir/calendar-sync"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Services/TipJarService.swift \
  tests/TipJarTests.swift \
  -o "$build_dir/tip-jar"
"$build_dir/tip-jar"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift \
  XatuHelper/Models/PeriodSchedule.swift \
  XatuHelper/Models/TimetableEdit.swift \
  tests/TimetableEditTests.swift \
  -o "$build_dir/timetable-edit"
"$build_dir/timetable-edit"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift \
  XatuHelper/Models/PeriodSchedule.swift \
  XatuHelper/Models/PeerTimetable.swift \
  XatuHelper/Services/TimetableShareCodec.swift \
  tests/PeerTimetableTests.swift \
  -o "$build_dir/peer-timetable"
"$build_dir/peer-timetable"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift XatuHelper/Models/Exam.swift \
  XatuHelper/Models/TimetableEdit.swift XatuHelper/Models/PeriodSchedule.swift \
  XatuHelper/Models/StandaloneTimetable.swift \
  XatuHelper/Services/CalendarSchedulePlanner.swift \
  XatuHelper/Intents/ShortcutDataReader.swift \
  tests/StandaloneModeTests.swift \
  -o "$build_dir/standalone-mode"
"$build_dir/standalone-mode"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift XatuHelper/Models/PeriodSchedule.swift \
  XatuHelper/Models/TimetableEdit.swift \
  XatuHelper/Models/PeerTimetable.swift \
  XatuHelper/Models/StandaloneTimetable.swift \
  XatuHelper/Models/UniversalImportModels.swift \
  XatuHelper/Services/UniversalImportCatalog.swift \
  XatuHelper/Services/AITimetableImportParser.swift \
  tests/UniversalImportTests.swift \
  -o "$build_dir/universal-import"
"$build_dir/universal-import"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/CampusNoticeModels.swift \
  XatuHelper/Services/CampusNoticeParser.swift \
  tests/CampusNoticeParserTests.swift \
  -o "$build_dir/campus-notice-parser"
"$build_dir/campus-notice-parser"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift \
  XatuHelper/Models/PeriodSchedule.swift \
  XatuHelper/Models/FreeClassroom.swift \
  tests/FreeClassroomTests.swift \
  -o "$build_dir/free-classroom"
"$build_dir/free-classroom"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift XatuHelper/Models/Grade.swift \
  XatuHelper/Models/Exam.swift XatuHelper/Models/Plan.swift XatuHelper/Models/PlanCatalog.swift \
  XatuHelper/Services/TimetableParser.swift XatuHelper/Services/EamsService.swift \
  XatuHelper/Services/GraduateParser.swift \
  tests/GraduateParserTests.swift \
  -o "$build_dir/graduate-parser"
"$build_dir/graduate-parser"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift \
  XatuHelper/Services/CookieVault.swift \
  XatuHelper/Services/Crypto.swift \
  XatuHelper/Services/CASService.swift \
  tests/CookieAndAuthTests.swift \
  -o "$build_dir/cookie-and-auth"
"$build_dir/cookie-and-auth"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift XatuHelper/Models/Exam.swift \
  XatuHelper/Models/TimetableEdit.swift XatuHelper/Models/PeriodSchedule.swift \
  XatuHelper/Models/ScheduleItem.swift XatuHelper/Services/ScheduleStore.swift \
  XatuHelper/Services/ScheduleNotificationPlanner.swift \
  XatuHelper/Services/WidgetSnapshot.swift \
  tests/ScheduleTests.swift \
  -o "$build_dir/schedule"
"$build_dir/schedule"
swiftc -module-cache-path "$build_dir/modules" \
  XatuHelper/Models/Course.swift XatuHelper/Models/Exam.swift \
  XatuHelper/Models/TimetableEdit.swift XatuHelper/Models/PeriodSchedule.swift \
  XatuHelper/Models/ChaoxingModels.swift XatuHelper/Models/ScheduleItem.swift \
  XatuHelper/Services/ScheduleStore.swift XatuHelper/Services/ChaoxingService.swift \
  XatuHelper/Services/ChaoxingSyncEngine.swift \
  tests/ChaoxingTests.swift \
  -o "$build_dir/chaoxing"
"$build_dir/chaoxing"
node tests/universal-engines.test.mjs
