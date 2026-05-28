import { useEffect } from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';

export function InviteRedirect() {
    const [searchParams] = useSearchParams();
    const navigate = useNavigate();
    const inviteId = searchParams.get('id');

    useEffect(() => {
        if (inviteId) {
            navigate(`/settings?inviteId=${inviteId}`);
        } else {
            navigate('/');
        }
    }, [inviteId, navigate]);

    return (
        <div className="flex items-center justify-center min-h-screen bg-[#0B1121]">
            <div className="animate-spin rounded-full h-12 w-12 border-t-2 border-b-2 border-blue-500"></div>
        </div>
    );
}
