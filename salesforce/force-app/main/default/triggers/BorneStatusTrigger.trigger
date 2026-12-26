/**
 * Keeps Last_Status_Timestamp__c in step with Status__c. Telemetry sets both from
 * the charger's own clock; any other change (the repair flow, an edit by a user)
 * is stamped with the current time, so the simulator can tell it is recent.
 * New points keep an empty timestamp, so their first event always applies.
 */
trigger BorneStatusTrigger on Borne__c (before update) {
    for (Borne__c borne : Trigger.new) {
        Borne__c previous = Trigger.oldMap.get(borne.Id);
        if (borne.Status__c != previous.Status__c &&
            borne.Last_Status_Timestamp__c == previous.Last_Status_Timestamp__c) {
            borne.Last_Status_Timestamp__c = System.now();
        }
    }
}
