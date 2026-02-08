import { useState, useRef, useEffect } from 'react';
import { ChevronDown } from 'lucide-react';
import { Button } from './Button';
import './Dropdown.css';

interface DropdownOption {
    label: string;
    value: string;
    icon?: React.ElementType;
}

interface DropdownProps {
    label: string;
    options: DropdownOption[];
    onSelect: (value: string) => void;
    icon?: React.ElementType;
    disabled?: boolean;
    className?: string;
}

export function Dropdown({ label, options, onSelect, icon: Icon, disabled, className = '' }: DropdownProps) {
    const [isOpen, setIsOpen] = useState(false);
    const dropdownRef = useRef<HTMLDivElement>(null);

    useEffect(() => {
        const handleClickOutside = (event: MouseEvent) => {
            if (dropdownRef.current && !dropdownRef.current.contains(event.target as Node)) {
                setIsOpen(false);
            }
        };

        document.addEventListener('mousedown', handleClickOutside);
        return () => document.removeEventListener('mousedown', handleClickOutside);
    }, []);

    const handleSelect = (value: string) => {
        onSelect(value);
        setIsOpen(false);
    };

    return (
        <div className={`dropdown-container ${className}`} ref={dropdownRef}>
            <Button
                variant="primary"
                onClick={() => setIsOpen(!isOpen)}
                disabled={disabled}
                className="dropdown-trigger"
            >
                {Icon && <Icon size={18} />}
                {label}
                <ChevronDown size={16} className={`dropdown-chevron ${isOpen ? 'open' : ''}`} />
            </Button>

            {isOpen && (
                <div className="dropdown-menu">
                    {options.map((option) => (
                        <button
                            key={option.value}
                            className="dropdown-item"
                            onClick={() => handleSelect(option.value)}
                        >
                            {option.icon && <option.icon size={16} className="dropdown-item-icon" />}
                            {option.label}
                        </button>
                    ))}
                </div>
            )}
        </div>
    );
}
