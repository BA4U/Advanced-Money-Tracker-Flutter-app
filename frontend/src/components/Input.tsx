import clsx from 'clsx';
import './Input.css';

interface InputProps extends React.InputHTMLAttributes<HTMLInputElement> {
    label?: string;
    error?: string;
}

export function Input({ label, error, className, ...props }: InputProps) {
    return (
        <div className="input-wrapper">
            {label && <label className="input-label">{label}</label>}
            <input
                className={clsx('input', error && 'input-error', className)}
                {...props}
            />
            {error && <span className="input-error-text">{error}</span>}
        </div>
    );
}
