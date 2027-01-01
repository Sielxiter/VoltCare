@IsTest
private class TechnicianAssignerTest {
    @IsTest
    static void leastBusyTechnicianOfTheSectorIsChosen() {
        Contact busy = technician('Busy', 'North');
        Contact free = technician('Free', 'North');
        technician('Other sector', 'South');
        openCases(busy, 'Medium', 2);

        System.assertEquals(free.Id, chooseOne('North', 'Medium'));
    }

    @IsTest
    static void highPriorityCasesCountDouble() {
        Contact withHigh = technician('One high', 'North');
        Contact withMedium = technician('Two medium', 'North');
        openCases(withHigh, 'High', 2);
        openCases(withMedium, 'Medium', 3);

        System.assertEquals(withMedium.Id, chooseOne('North', 'Medium'), 'Load 3 beats load 4');
    }

    @IsTest
    static void closedCasesDoNotCount() {
        Contact withClosed = technician('Closed work', 'North');
        Contact withOpen = technician('Open work', 'North');
        Case done = openCases(withClosed, 'Medium', 1)[0];
        done.Status = 'Closed';
        update as system done;
        openCases(withOpen, 'Medium', 1);

        System.assertEquals(withClosed.Id, chooseOne('North', 'Medium'));
    }

    @IsTest
    static void onATieTheLongestWaitingTechnicianIsChosen() {
        Contact recent = technician('Recent', 'North');
        Contact waiting = technician('Waiting', 'North');
        Case older = closedCase(waiting);
        Case newer = closedCase(recent);
        Test.setCreatedDate(older.Id, System.now().addDays(-3));
        Test.setCreatedDate(newer.Id, System.now().addHours(-1));

        System.assertEquals(waiting.Id, chooseOne('North', 'Medium'));
    }

    @IsTest
    static void techniciansOnLeaveAreSkipped() {
        Contact away = technician('Away', 'North');
        away.On_Leave__c = true;
        update as system away;
        Contact present = technician('Present', 'North');
        openCases(present, 'High', 3);

        System.assertEquals(present.Id, chooseOne('North', 'Medium'));
    }

    @IsTest
    static void anotherSectorCoversASectorWithoutTechnicians() {
        Contact busySouth = technician('Busy south', 'South');
        Contact freeWest = technician('Free west', 'West');
        openCases(busySouth, 'Medium', 1);

        System.assertEquals(freeWest.Id, chooseOne('East', 'Medium'));
        System.assertEquals(freeWest.Id, chooseOne(null, 'Medium'));
    }

    @IsTest
    static void noTechnicianGivesAnEmptyResult() {
        System.assertEquals(null, chooseOne('North', 'Medium'));
    }

    @IsTest
    static void casesCreatedTogetherAreSpreadOut() {
        Contact first = technician('First', 'North');
        Contact second = technician('Second', 'North');
        List<TechnicianAssigner.Request> requests = new List<TechnicianAssigner.Request>();
        for (Integer i = 0; i < 4; i++) {
            requests.add(request('North', 'Medium'));
        }

        Map<Id, Integer> countById = new Map<Id, Integer>{ first.Id => 0, second.Id => 0 };
        for (TechnicianAssigner.Result result : TechnicianAssigner.choose(requests)) {
            countById.put(result.technicianId, countById.get(result.technicianId) + 1);
        }

        System.assertEquals(2, countById.get(first.Id));
        System.assertEquals(2, countById.get(second.Id));
    }

    @IsTest
    static void faultFlowAssignsTheLeastBusyTechnician() {
        Contact busy = technician('Busy', 'North');
        Contact free = technician('Free', 'North');
        openCases(busy, 'Medium', 1);
        Borne__c borne = VoltCareTestData.chargingPoint('Disponible');
        update as system new Station__c(Id = borne.Station__c, Routing_Sector__c = 'North');

        borne.Status__c = 'Hors service';
        update as system borne;

        Case created = [
            SELECT Assigned_Technician__c, Maintenance_Type__c
            FROM Case
            WHERE Borne__c = :borne.Id
            WITH SYSTEM_MODE
        ];
        System.assertEquals(free.Id, created.Assigned_Technician__c);
        System.assertEquals('Corrective', created.Maintenance_Type__c);
    }

    private static Id chooseOne(String sector, String priority) {
        return TechnicianAssigner.choose(new List<TechnicianAssigner.Request>{ request(sector, priority) })[0].technicianId;
    }

    private static TechnicianAssigner.Request request(String sector, String priority) {
        TechnicianAssigner.Request request = new TechnicianAssigner.Request();
        request.sector = sector;
        request.priority = priority;
        return request;
    }

    private static Contact technician(String name, String sector) {
        Contact technician = new Contact(
            LastName = name,
            Contact_Type__c = 'Technician',
            Sector__c = sector,
            External_Id__c = 'TEST-TECH-' + VoltCareTestData.uniqueKey()
        );
        insert as system technician;
        return technician;
    }

    private static List<Case> openCases(Contact technician, String priority, Integer count) {
        List<Case> cases = new List<Case>();
        for (Integer i = 0; i < count; i++) {
            cases.add(new Case(
                Subject = 'Test case',
                Status = 'New',
                Priority = priority,
                Assigned_Technician__c = technician.Id
            ));
        }
        insert as system cases;
        return cases;
    }

    private static Case closedCase(Contact technician) {
        Case item = new Case(Subject = 'Old case', Status = 'Closed', Assigned_Technician__c = technician.Id);
        insert as system item;
        return item;
    }
}
