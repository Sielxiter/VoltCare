/**
 * Backs the Control Center page: shows the state of the demo and drives the IoT
 * simulator. The simulator cannot be reached from Salesforce, so the buttons write
 * to Salesforce records (Simulator_Control__c, Borne__c.Demo_Command__c) that the
 * gateway reads every few seconds and passes on to the simulator.
 *
 * Runs in user mode: only users who may edit charging points and Cases can use it.
 */
public with sharing class ControlCenterController {
    @TestVisible
    private static final String CONTROL_NAME = 'Default';
    @TestVisible
    private static final Set<String> COMMANDS = new Set<String>{ 'FAULT', 'WEAR' };
    private static final Integer MIN_INTERVAL = 3;
    private static final Integer MAX_INTERVAL = 60;

    public class Status {
        @AuraEnabled public Boolean running;
        @AuraEnabled public Integer intervalSeconds;
        @AuraEnabled public Datetime lastEventAt;
        @AuraEnabled public Integer apiUsed;
        @AuraEnabled public Integer apiLimit;
        @AuraEnabled public Integer openCases;
        @AuraEnabled public List<Point> points;
    }

    public class Point {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String code;
        @AuraEnabled public String status;
        @AuraEnabled public Decimal riskScore;
        @AuraEnabled public Integer openCases;
        // The latest open preventive Case, if any, and the AI score that opened it.
        @AuraEnabled public Id riskCaseId;
        @AuraEnabled public String riskCaseNumber;
        @AuraEnabled public Decimal riskCaseScore;
    }

    @AuraEnabled
    public static Status getStatus() {
        Simulator_Control__c control = control();
        Status result = new Status();
        result.running = control.Running__c;
        result.intervalSeconds = control.Interval_Seconds__c == null ? 10 : control.Interval_Seconds__c.intValue();

        Map<Id, Integer> openCasesByBorne = new Map<Id, Integer>();
        Map<Id, Case> riskCaseByBorne = new Map<Id, Case>();
        result.openCases = 0;
        for (Case item : [
            SELECT Id, CaseNumber, Borne__c, Risk_Score__c
            FROM Case
            WHERE IsClosed = false AND Borne__c != null
            ORDER BY CreatedDate DESC
            LIMIT 2000
        ]) {
            Integer total = openCasesByBorne.containsKey(item.Borne__c) ? openCasesByBorne.get(item.Borne__c) : 0;
            openCasesByBorne.put(item.Borne__c, total + 1);
            result.openCases++;
            // Preventive Cases record the score that opened them; keep the latest one.
            if (item.Risk_Score__c != null && !riskCaseByBorne.containsKey(item.Borne__c)) {
                riskCaseByBorne.put(item.Borne__c, item);
            }
        }

        result.points = new List<Point>();
        for (Borne__c borne : [
            SELECT Id, Name, External_Id__c, Status__c, Risk_Score__c, Last_Communication__c
            FROM Borne__c
            ORDER BY External_Id__c
        ]) {
            Point point = new Point();
            point.id = borne.Id;
            point.name = borne.Name;
            point.code = borne.External_Id__c;
            point.status = borne.Status__c;
            point.riskScore = borne.Risk_Score__c;
            point.openCases = openCasesByBorne.containsKey(borne.Id) ? openCasesByBorne.get(borne.Id) : 0;
            Case riskCase = riskCaseByBorne.get(borne.Id);
            if (riskCase != null) {
                point.riskCaseId = riskCase.Id;
                point.riskCaseNumber = riskCase.CaseNumber;
                point.riskCaseScore = riskCase.Risk_Score__c;
            }
            result.points.add(point);
            if (borne.Last_Communication__c != null &&
                (result.lastEventAt == null || borne.Last_Communication__c > result.lastEventAt)) {
                result.lastEventAt = borne.Last_Communication__c;
            }
        }

        System.OrgLimit api = OrgLimits.getMap().get('DailyApiRequests');
        if (api != null) {
            result.apiUsed = api.getValue();
            result.apiLimit = api.getLimit();
        }
        return result;
    }

    /** True if the AI risk service answers its health check. */
    @AuraEnabled
    public static Boolean checkAi() {
        HttpRequest request = new HttpRequest();
        request.setEndpoint('callout:VoltCare_AI/health');
        request.setMethod('GET');
        request.setTimeout(5000);
        try {
            return new Http().send(request).getStatusCode() == 200;
        } catch (CalloutException e) {
            return false;
        }
    }

    @AuraEnabled
    public static void setRunning(Boolean running) {
        Simulator_Control__c control = control();
        control.Running__c = running == true;
        save(control);
    }

    @AuraEnabled
    public static void setInterval(Integer seconds) {
        if (seconds == null || seconds < MIN_INTERVAL || seconds > MAX_INTERVAL) {
            throw new AuraHandledException('The interval must be between ' + MIN_INTERVAL + ' and ' + MAX_INTERVAL + ' seconds.');
        }
        Simulator_Control__c control = control();
        control.Interval_Seconds__c = seconds;
        save(control);
    }

    /** FAULT breaks the point now; WEAR wears it out so its risk score climbs within a minute. */
    @AuraEnabled
    public static void sendCommand(Id borneId, String command) {
        if (borneId == null || !COMMANDS.contains(command)) {
            throw new AuraHandledException('Unknown command.');
        }
        update new Borne__c(Id = borneId, Demo_Command__c = command, Demo_Command_At__c = System.now());
    }

    /** Closes the point's open Cases and puts it back in service; the simulator resets its wear. */
    @AuraEnabled
    public static void repair(Id borneId) {
        if (borneId == null) {
            throw new AuraHandledException('Choose a charging point.');
        }
        closeCases([SELECT Id FROM Case WHERE Borne__c = :borneId AND IsClosed = false]);
        update new Borne__c(Id = borneId, Status__c = 'Disponible', Last_Maintenance__c = System.now());
    }

    /**
     * Starts the demo again from a clean state: every Case on a charging point is
     * closed, every active session ended, and every point is available, serviced
     * and without risk history.
     */
    @AuraEnabled
    public static Integer resetDemo() {
        List<Case> openCases = [SELECT Id FROM Case WHERE Borne__c != null AND IsClosed = false];
        closeCases(openCases);

        List<Session_Recharge__c> sessions = [SELECT Id FROM Session_Recharge__c WHERE Status__c = 'En cours'];
        for (Session_Recharge__c session : sessions) {
            session.Status__c = 'Terminée';
            session.End_Time__c = System.now();
        }
        update sessions;

        List<Borne__c> bornes = [SELECT Id FROM Borne__c];
        for (Borne__c borne : bornes) {
            borne.Status__c = 'Disponible';
            borne.Last_Maintenance__c = System.now();
            borne.Risk_Score__c = null;
            borne.Risk_Score_History__c = null;
            borne.Demo_Command__c = null;
            borne.Demo_Command_At__c = null;
        }
        update bornes;
        return openCases.size();
    }

    private static void closeCases(List<Case> cases) {
        for (Case item : cases) {
            item.Status = 'Closed';
        }
        update cases;
    }

    private static Simulator_Control__c control() {
        List<Simulator_Control__c> controls = [
            SELECT Id, Running__c, Interval_Seconds__c
            FROM Simulator_Control__c
            WHERE Name = :CONTROL_NAME
            LIMIT 1
        ];
        return controls.isEmpty()
            ? new Simulator_Control__c(Name = CONTROL_NAME, Running__c = true, Interval_Seconds__c = 10)
            : controls[0];
    }

    private static void save(Simulator_Control__c control) {
        upsert control;
    }
}
