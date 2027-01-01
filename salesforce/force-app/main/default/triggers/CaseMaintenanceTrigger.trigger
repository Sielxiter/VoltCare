trigger CaseMaintenanceTrigger on Case (after update) {
    BorneMaintenanceTracker.recordClosedCases(Trigger.new, Trigger.oldMap);
}
