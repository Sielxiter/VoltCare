import { LightningElement } from 'lwc';
import isGuest from '@salesforce/user/isGuest';
import basePath from '@salesforce/community/basePath';
import register from '@salesforce/apex/PortalRegisterController.register';

const STRENGTH = ['Too short', 'Weak', 'Fair', 'Good', 'Strong'];

export default class VoltcareRegister extends LightningElement {
    firstName = '';
    lastName = '';
    email = '';
    password = '';
    confirm = '';
    showPassword = false;
    busy = false;
    error;

    connectedCallback() {
        if (!isGuest) {
            window.location.replace(this.homeUrl);
            return;
        }
        this.onPageShow = (event) => { if (event.persisted) window.location.reload(); };
        window.addEventListener('pageshow', this.onPageShow);
    }

    disconnectedCallback() {
        if (this.onPageShow) window.removeEventListener('pageshow', this.onPageShow);
    }

    get homeUrl() { return `${basePath}/`; }
    get loginUrl() { return `${basePath}/login`; }
    get passwordType() { return this.showPassword ? 'text' : 'password'; }
    get toggleLabel() { return this.showPassword ? 'Hide' : 'Show'; }
    get buttonLabel() { return this.busy ? 'Creating your account…' : 'Create account'; }
    get year() { return new Date().getFullYear(); }

    get strength() {
        const value = this.password;
        if (value.length < 8) return value ? 0 : -1;
        let score = 1;
        if (/[a-z]/.test(value) && /[A-Z]/.test(value)) score += 1;
        if (/\d/.test(value)) score += 1;
        if (/[^A-Za-z0-9]/.test(value) || value.length >= 12) score += 1;
        return Math.min(score, 4);
    }
    get showMeter() { return this.strength >= 0; }
    get meterClass() { return `meter s${Math.max(this.strength, 1)}`; }
    get strengthLabel() { return STRENGTH[Math.max(this.strength, 0)]; }

    handleInput(event) {
        this[event.target.name] = event.target.value;
        this.error = undefined;
    }
    togglePassword() { this.showPassword = !this.showPassword; }

    validate() {
        if (!this.firstName.trim() || !this.lastName.trim()) return 'Enter your first and last name.';
        if (!/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(this.email.trim())) return 'Enter a valid email address.';
        if (this.password.length < 8) return 'Your password needs at least 8 characters.';
        if (this.password !== this.confirm) return 'The two passwords do not match.';
        return undefined;
    }

    async handleSubmit(event) {
        event.preventDefault();
        if (this.busy) return;
        this.error = this.validate();
        if (this.error) return;
        this.busy = true;
        try {
            const url = await register({
                firstName: this.firstName,
                lastName: this.lastName,
                email: this.email,
                password: this.password,
                startUrl: this.homeUrl
            });
            window.location.assign(url || this.loginUrl);
        } catch (e) {
            this.error = e?.body?.message || 'We could not create your account. Please try again.';
            this.busy = false;
        }
    }
}
