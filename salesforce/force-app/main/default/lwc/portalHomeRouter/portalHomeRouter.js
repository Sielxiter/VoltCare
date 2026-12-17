import { LightningElement } from 'lwc';
import hasCustomerAccess from '@salesforce/customPermission/VoltCare_Customer_Portal';
import hasTechnicianAccess from '@salesforce/customPermission/VoltCare_Technician_Portal';

export default class PortalHomeRouter extends LightningElement {
    destination;
    error;
    connectedCallback() {
        this.destination = hasCustomerAccess && hasTechnicianAccess ? 'choose'
            : hasCustomerAccess ? 'customer' : hasTechnicianAccess ? 'technician' : 'denied';
    }
    get loading() { return !this.error && !this.destination; }
    get customer() { return this.destination === 'customer'; }
    get technician() { return this.destination === 'technician'; }
    get choose() { return this.destination === 'choose'; }
    get denied() { return this.destination === 'denied'; }
    openCustomer() { this.destination = 'customer'; }
    openTechnician() { this.destination = 'technician'; }
}
