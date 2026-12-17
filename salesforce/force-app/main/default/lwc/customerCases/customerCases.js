import { LightningElement } from 'lwc';
import getMyCases from '@salesforce/apex/CustomerCaseController.getMyCases';
import createCase from '@salesforce/apex/CustomerCaseController.createCase';
import getStations from '@salesforce/apex/CustomerStationController.getStations';
export default class CustomerCases extends LightningElement {
    cases = [];
    loading = false;
    error;
    subject = '';
    description = '';
    borneId = '';
    pointOptions = [];
    submitting = false;
    submitError;
    message;
    connectedCallback() {
        this.refresh();
        this.loadPoints();
    }
    async loadPoints() {
        try {
            const stations = await getStations();
            this.pointOptions = [
                { label: 'Not related to a charging point', value: '' },
                ...stations.flatMap((station) => station.chargingPoints.map((point) => ({
                    label: `${station.name} - ${point.name}`, value: point.id
                })))
            ];
        } catch (error) {
            this.submitError = error?.body?.message || 'Charging points could not be loaded.';
        }
    }
    handleChange(event) { this[event.target.name] = event.detail.value; }
    async submit() {
        const fields = [...this.template.querySelectorAll('lightning-input, lightning-textarea')];
        if (!fields.reduce((valid, field) => field.reportValidity() && valid, true)) return;
        this.submitting = true;
        this.submitError = undefined;
        this.message = undefined;
        try {
            const caseNumber = await createCase({
                subject: this.subject, description: this.description, borneId: this.borneId || null
            });
            this.message = `Your problem was reported as case #${caseNumber}.`;
            this.subject = '';
            this.description = '';
            this.borneId = '';
            await this.refresh();
        } catch (error) {
            this.submitError = error?.body?.message || 'Your problem could not be sent. Please try again.';
        } finally {
            this.submitting = false;
        }
    }
    async refresh() {
        this.loading = true;
        this.error = undefined;
        try { this.cases = await getMyCases(); }
        catch (error) { this.error = error?.body?.message || 'Your cases could not be loaded. Please try again.'; }
        finally { this.loading = false; }
    }
    get hasCases() { return this.cases.length > 0; }
    get empty() { return !this.loading && !this.error && !this.cases.length; }
}
