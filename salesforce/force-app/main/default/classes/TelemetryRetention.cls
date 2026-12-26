/**
 * Keeps telemetry storage small. A Developer Edition org has 5 MB of data storage
 * (about 2,500 records), and every simulator event stores one Processed_Event__c and,
 * for readings, one Mesure_Borne__c.
 *
 * Records older than one hour are deleted. Because an hour of simulation can still be
 * far more than the org can hold, only the newest MAX_RECORDS of each are kept as well.
 * Nothing else reads old measurements, and duplicate checks only need recent events.
 */
public without sharing class TelemetryRetention {
    @TestVisible private static Integer maxRecords = 600;
    @TestVisible private static Integer retentionMinutes = 60;
    // Bounded so one run stays well inside the DML row limit.
    private static final Integer MAX_DELETES_PER_RUN = 2000;

    public static void purge() {
        purgeObject('Mesure_Borne__c');
        purgeObject('Processed_Event__c');
    }

    private static void purgeObject(String objectName) {
        Datetime cutoff = Datetime.now().addMinutes(-retentionMinutes);
        Integer keep = maxRecords;
        // CreatedDate of the record just past the cap: everything older than it goes too.
        List<SObject> pastCap = Database.query(
            'SELECT CreatedDate FROM ' + objectName +
            ' WITH SYSTEM_MODE ORDER BY CreatedDate DESC LIMIT 1 OFFSET :keep'
        );
        if (!pastCap.isEmpty()) {
            Datetime capDate = (Datetime) pastCap[0].get('CreatedDate');
            if (capDate > cutoff) {
                cutoff = capDate;
            }
        }
        Integer limitRows = MAX_DELETES_PER_RUN;
        List<SObject> expired = Database.query(
            'SELECT Id FROM ' + objectName +
            ' WHERE CreatedDate <= :cutoff WITH SYSTEM_MODE ORDER BY CreatedDate LIMIT :limitRows'
        );
        if (expired.isEmpty()) {
            return;
        }
        Database.delete(expired, false, AccessLevel.SYSTEM_MODE);
        // Records in the Recycle Bin would still take space until it is emptied.
        Database.emptyRecycleBin(expired);
    }
}
