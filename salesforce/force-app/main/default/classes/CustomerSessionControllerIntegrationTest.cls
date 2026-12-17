/** Runs as the demo customer so that permissions and sharing are really exercised. */
@IsTest(SeeAllData=true)
private class CustomerSessionControllerIntegrationTest {
    private static User customer() {
        return [SELECT Id, ContactId FROM User WHERE Username = 'client1.portal@voltcare-demo.example' LIMIT 1];
    }

    private static Borne__c availablePoint() {
        String suffix = String.valueOf(DateTime.now().getTime());
        Station__c station = new Station__c(Name='Portal session test station', External_Id__c='PORTAL-STATION-' + suffix);
        insert station;
        Borne__c borne = new Borne__c(Name='Portal session test point', External_Id__c='PORTAL-BORNE-' + suffix, Station__c=station.Id, Status__c='Disponible');
        insert borne;
        return borne;
    }

    @IsTest static void customerCanStartAndStopASession() {
        User customer = customer();
        Borne__c borne = availablePoint();
        Id sessionId;
        System.runAs(customer) {
            sessionId = CustomerSessionController.startSession(borne.Id);
            System.assertEquals(sessionId, CustomerSessionController.getActiveSession().id);
        }
        Session_Recharge__c session = [SELECT Client__c, Borne__c, Status__c FROM Session_Recharge__c WHERE Id = :sessionId];
        System.assertEquals(customer.ContactId, session.Client__c);
        System.assertEquals(borne.Id, session.Borne__c);
        System.assertEquals('En cours', session.Status__c);
        Borne__c started = [SELECT Status__c, Last_Status_Timestamp__c FROM Borne__c WHERE Id = :borne.Id];
        System.assertEquals('En charge', started.Status__c);
        System.assertNotEquals(null, started.Last_Status_Timestamp__c);

        System.runAs(customer) {
            CustomerSessionController.stopSession(sessionId);
            System.assertEquals('Terminée', CustomerSessionController.getMySessions()[0].status);
        }
        System.assertEquals('Disponible', [SELECT Status__c FROM Borne__c WHERE Id = :borne.Id].Status__c);
    }

    @IsTest static void stoppingKeepsAFaultyPointOutOfService() {
        User customer = customer();
        Borne__c borne = availablePoint();
        Id sessionId;
        System.runAs(customer) { sessionId = CustomerSessionController.startSession(borne.Id); }
        borne.Status__c = 'Hors service';
        update borne;
        System.runAs(customer) { CustomerSessionController.stopSession(sessionId); }
        System.assertEquals('Terminée', [SELECT Status__c FROM Session_Recharge__c WHERE Id = :sessionId].Status__c);
        System.assertEquals('Hors service', [SELECT Status__c FROM Borne__c WHERE Id = :borne.Id].Status__c);
    }

    @IsTest static void customerCannotSeeOrStopAnotherCustomersSession() {
        Borne__c borne = availablePoint();
        Contact other = new Contact(LastName='Other session customer');
        insert other;
        Session_Recharge__c foreign = new Session_Recharge__c(
            External_Id__c='PORTAL-FOREIGN-' + DateTime.now().getTime(), Borne__c=borne.Id,
            Client__c=other.Id, Start_Time__c=DateTime.now(), Status__c='En cours'
        );
        insert foreign;
        System.runAs(customer()) {
            for (CustomerSessionController.SessionSummary item : CustomerSessionController.getMySessions()) {
                System.assertNotEquals(foreign.Id, item.id);
            }
            Boolean denied = false;
            try { CustomerSessionController.stopSession(foreign.Id); }
            catch (AuraHandledException expected) { denied = true; }
            System.assert(denied, 'Another customer\'s session must not be stoppable');
        }
    }

    @IsTest static void rejectsMissingIds() {
        System.runAs(customer()) {
            Integer rejected = 0;
            try { CustomerSessionController.startSession(null); } catch (AuraHandledException expected) { rejected++; }
            try { CustomerSessionController.stopSession(null); } catch (AuraHandledException expected) { rejected++; }
            System.assertEquals(2, rejected);
        }
    }
}
