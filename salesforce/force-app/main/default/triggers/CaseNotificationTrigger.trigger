trigger CaseNotificationTrigger on Case (after insert, after update) {
    Set<Id> caseIds = new Set<Id>();
    for (Case item : Trigger.new) {
        Boolean newlyAssigned = Trigger.isInsert ||
            item.Assigned_Technician__c != Trigger.oldMap.get(item.Id).Assigned_Technician__c;
        if (item.Assigned_Technician__c != null && !item.IsClosed && newlyAssigned) {
            caseIds.add(item.Id);
        }
    }
    // Apex tests cannot chain jobs, so a Case created inside a test's queueable is not notified.
    if (!caseIds.isEmpty() && !(Test.isRunningTest() && System.isQueueable())) {
        System.enqueueJob(new TelegramNotificationJob(caseIds));
    }
}
