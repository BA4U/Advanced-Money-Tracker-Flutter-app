import { AlertCircle, X } from 'lucide-react';
import { Button } from './Button';
import './ConfirmModal.css';

interface ConfirmModalProps {
    isOpen: boolean;
    onClose: () => void;
    onConfirm: () => void;
    title: string;
    message: string;
    confirmLabel?: string;
    cancelLabel?: string;
    variant?: 'danger' | 'warning' | 'primary';
}

export function ConfirmModal({
    isOpen,
    onClose,
    onConfirm,
    title,
    message,
    confirmLabel = 'Confirm',
    cancelLabel = 'Cancel',
    variant = 'danger'
}: ConfirmModalProps) {
    if (!isOpen) return null;

    return (
        <div className="confirm-modal-overlay" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
            <div className="confirm-modal animate-scale-up">
                <button className="confirm-modal-close" onClick={onClose} title="Close">
                    <X size={20} />
                </button>

                <div className="confirm-modal-content">
                    <div className={`confirm-modal-icon ${variant}`}>
                        <AlertCircle size={32} />
                    </div>

                    <h2 className="confirm-modal-title">{title}</h2>
                    <p className="confirm-modal-message">{message}</p>
                </div>

                <div className="confirm-modal-footer">
                    <Button variant="secondary" onClick={onClose}>
                        {cancelLabel}
                    </Button>
                    <Button
                        variant={variant === 'danger' ? 'danger' : 'primary'}
                        onClick={() => {
                            onConfirm();
                            onClose();
                        }}
                    >
                        {confirmLabel}
                    </Button>
                </div>
            </div>
        </div>
    );
}
