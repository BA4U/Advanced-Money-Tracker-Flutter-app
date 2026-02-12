import jsPDF from 'jspdf';
import type { Transaction, UserProfile } from '../types';
import { CATEGORY_TYPE_INFO } from './categoryTypes';
import { calculateBalance, getCategoryTypeBreakdown } from '../services/firestore';

type TimePeriod = 'week' | 'month' | 'year' | 'all';

// Helper to strip emojis and weird characters
const cleanText = (text: string) => {
    return text.replace(/([\u2700-\u27BF]|[\uE000-\uF8FF]|\uD83C[\uDC00-\uDFFF]|\uD83D[\uDC00-\uDFFF]|[\u2011-\u26FF]|\uD83E[\uDD10-\uDDFF])/g, '').trim();
};

export function generatePDF(
    allTransactions: Transaction[],
    userProfile: UserProfile | null,
    currencySymbol: string,
    timePeriod: TimePeriod = 'month'
) {
    // Filter transactions based on time period
    let transactions = allTransactions;

    const now = new Date();
    if (timePeriod === 'week') {
        const startOfWeek = new Date(now.setDate(now.getDate() - now.getDay()));
        startOfWeek.setHours(0, 0, 0, 0);
        transactions = allTransactions.filter(t => t.date >= startOfWeek.getTime());
    } else if (timePeriod === 'month') {
        const startOfMonth = new Date(now.getFullYear(), now.getMonth(), 1);
        transactions = allTransactions.filter(t => t.date >= startOfMonth.getTime());
    } else if (timePeriod === 'year') {
        const startOfYear = new Date(now.getFullYear(), 0, 1);
        transactions = allTransactions.filter(t => t.date >= startOfYear.getTime());
    }
    // 'all' uses all transactions (no filter)

    const doc = new jsPDF();
    const pageWidth = doc.internal.pageSize.getWidth();
    const pageHeight = doc.internal.pageSize.getHeight();
    let yPosition = 20;

    // Set dark background for entire page
    doc.setFillColor(13, 17, 26); // #0D111A - Dark blue-black
    doc.rect(0, 0, pageWidth, pageHeight, 'F');

    // Helper functions
    const addText = (text: string, x: number, y: number, fontSize = 12, style: 'normal' | 'bold' = 'normal', align: 'left' | 'center' | 'right' = 'left', color: [number, number, number] | null = null) => {
        doc.setFontSize(fontSize);
        doc.setFont('helvetica', style); // Force standard font
        if (color) doc.setTextColor(color[0], color[1], color[2]);
        doc.text(cleanText(text), x, y, { align });
    };

    const addLine = (y: number) => {
        doc.setDrawColor(100, 100, 100); // Gray
        doc.setLineWidth(0.5);
        doc.line(20, y, pageWidth - 20, y);
    };

    const addSection = (title: string) => {
        if (yPosition > pageHeight - 40) {
            doc.addPage();
            // Add dark background to new page
            doc.setFillColor(13, 17, 26);
            doc.rect(0, 0, pageWidth, pageHeight, 'F');
            yPosition = 20;
        }
        doc.setTextColor(255, 255, 255); // White text
        addText(title, 20, yPosition, 16, 'bold');
        yPosition += 3;
        addLine(yPosition);
        yPosition += 10;
    };

    // --- Header ---
    doc.setFillColor(31, 41, 55);
    doc.rect(0, 0, pageWidth, 35, 'F');
    addText('Money Tracker Report', pageWidth / 2, 15, 20, 'bold', 'center', [255, 215, 0]);

    const periodLabel = timePeriod === 'week' ? 'This Week' :
        timePeriod === 'month' ? 'This Month' :
            timePeriod === 'year' ? 'This Year' : 'All Time';
    addText(periodLabel, pageWidth / 2, 25, 10, 'normal', 'center', [200, 200, 200]);

    yPosition = 50;

    // --- User Info ---
    addSection('Account Summary');
    addText(`Name: ${userProfile?.displayName || 'N/A'}`, 20, yPosition, 12, 'normal', 'left', [220, 220, 220]);
    yPosition += 8;
    addText(`Currency: ${currencySymbol} (${userProfile?.currency || 'INR'})`, 20, yPosition, 12, 'normal', 'left', [220, 220, 220]);
    yPosition += 8;
    addText(`Report Generated: ${new Date().toLocaleDateString()}`, 20, yPosition, 12, 'normal', 'left', [220, 220, 220]);
    yPosition += 20;

    // --- Financial Overview ---
    const balance = calculateBalance(transactions);
    addSection('Financial Overview');

    const boxY = yPosition;
    const boxWidth = 50;
    const boxHeight = 30;
    const boxGap = (pageWidth - 40 - (boxWidth * 3)) / 2;

    // Helper to draw summary box
    const drawSummaryBox = (x: number, color: [number, number, number], label: string, value: number) => {
        doc.setFillColor(color[0], color[1], color[2]);
        doc.roundedRect(x, boxY, boxWidth, boxHeight, 3, 3, 'F');
        addText(label, x + (boxWidth / 2), boxY + 10, 11, 'bold', 'center', [255, 255, 255]);
        addText(`${currencySymbol}${value.toLocaleString()}`, x + (boxWidth / 2), boxY + 22, 14, 'bold', 'center', [255, 255, 255]);
    };

    drawSummaryBox(20, [16, 185, 129], 'Income', balance.income);
    drawSummaryBox(20 + boxWidth + boxGap, [239, 68, 68], 'Expense', balance.expense);
    const balColor: [number, number, number] = balance.total >= 0 ? [59, 130, 246] : [245, 158, 11];
    drawSummaryBox(20 + (boxWidth + boxGap) * 2, balColor, 'Balance', balance.total);

    yPosition = boxY + boxHeight + 20;

    // --- Category Breakdown & Pie Chart ---
    const breakdown = getCategoryTypeBreakdown(transactions);
    const categories = [
        { ...CATEGORY_TYPE_INFO.need, value: breakdown.need },
        { ...CATEGORY_TYPE_INFO.want, value: breakdown.want },
        { ...CATEGORY_TYPE_INFO.investment, value: breakdown.investment },
        { ...CATEGORY_TYPE_INFO.savings, value: breakdown.savings },
    ].filter(c => c.value > 0);

    const totalExpense = categories.reduce((sum, cat) => sum + cat.value, 0);

    if (totalExpense > 0) {
        addSection('Expense Breakdown');

        // Draw Pie Chart (Vector)
        const pieX = 60;
        const pieY = yPosition + 35;
        const pieRadius = 30;
        let startAngle = 0;

        categories.forEach(cat => {
            const sliceAngle = (cat.value / totalExpense) * 2 * Math.PI;
            const endAngle = startAngle + sliceAngle;

            // Draw slice
            // Converting hex to RGB
            const r = parseInt(cat.color.slice(1, 3), 16);
            const g = parseInt(cat.color.slice(3, 5), 16);
            const b = parseInt(cat.color.slice(5, 7), 16);
            doc.setFillColor(r, g, b);

            // IMPROVED PIE DRAWING:
            // Using "triangle fan" approximation is easiest for robust PDF without plugins.
            const step = 0.1; // radian step
            for (let a = startAngle; a < endAngle; a += step) {
                const nextA = Math.min(a + step, endAngle);
                doc.triangle(
                    pieX, pieY,
                    pieX + pieRadius * Math.cos(a), pieY + pieRadius * Math.sin(a),
                    pieX + pieRadius * Math.cos(nextA), pieY + pieRadius * Math.sin(nextA),
                    'F'
                );
            }

            startAngle += sliceAngle;
        });

        // Legend Text (Right side of Pie)
        let legendY = yPosition + 10;
        categories.forEach(cat => {
            const percent = ((cat.value / totalExpense) * 100).toFixed(1);
            const r = parseInt(cat.color.slice(1, 3), 16);
            const g = parseInt(cat.color.slice(3, 5), 16);
            const b = parseInt(cat.color.slice(5, 7), 16);

            doc.setFillColor(r, g, b);
            doc.circle(110, legendY - 1, 3, 'F');

            // Clean the label (remove emoji icon from 'icon' field or just use label)
            addText(`${cat.label}`, 118, legendY, 11, 'bold', 'left', [255, 255, 255]);
            addText(`${percent}%`, 160, legendY, 11, 'normal', 'right', [200, 200, 200]);
            addText(`${currencySymbol}${cat.value.toLocaleString()}`, 190, legendY, 11, 'normal', 'right', [255, 255, 255]);

            legendY += 10;
        });

        yPosition += 80; // Space for pie + legend
    }

    // --- Recent Transactions ---
    addSection('Recent Transactions (Last 15)');

    // Header
    doc.setFillColor(55, 65, 81);
    doc.rect(20, yPosition, pageWidth - 40, 8, 'F');
    addText('Date', 25, yPosition + 6, 10, 'bold', 'left', [255, 255, 255]);
    addText('Category', 60, yPosition + 6, 10, 'bold', 'left', [255, 255, 255]);
    addText('Amount', pageWidth - 25, yPosition + 6, 10, 'bold', 'right', [255, 255, 255]);
    yPosition += 12;

    const recentTransactions = transactions.slice(0, 15);
    recentTransactions.forEach((txn, index) => {
        if (yPosition > pageHeight - 20) {
            doc.addPage();
            doc.setFillColor(13, 17, 26);
            doc.rect(0, 0, pageWidth, pageHeight, 'F');
            yPosition = 20;
        }

        if (index % 2 === 0) {
            doc.setFillColor(20, 25, 35);
            doc.rect(20, yPosition - 5, pageWidth - 40, 8, 'F');
        }

        const date = new Date(txn.date).toLocaleDateString();
        addText(date, 25, yPosition, 10, 'normal', 'left', [200, 200, 200]);
        addText(cleanText(txn.category), 60, yPosition, 10, 'normal', 'left', [220, 220, 220]);

        const isIncome = txn.type === 'income';
        const color: [number, number, number] = isIncome ? [16, 185, 129] : [239, 68, 68];
        const prefix = isIncome ? '+' : '-';
        addText(`${prefix}${currencySymbol}${txn.amount.toLocaleString()}`, pageWidth - 25, yPosition, 10, 'bold', 'right', color);

        yPosition += 8;
    });

    // --- Footer & Brand Signature ---
    doc.setFillColor(31, 41, 55);
    doc.rect(0, pageHeight - 25, pageWidth, 25, 'F');

    // Brand Line
    doc.setDrawColor(251, 81, 19); // Burning Orange
    doc.setLineWidth(1);
    doc.line(20, pageHeight - 20, pageWidth - 20, pageHeight - 20);

    addText('AI OPERATOR PREMIERE', 20, pageHeight - 12, 10, 'bold', 'left', [251, 81, 19]);
    addText('POWERED BY ADVANCED MONEY TRACKER', pageWidth / 2, pageHeight - 12, 8, 'normal', 'center', [150, 150, 150]);
    addText(new Date().getFullYear().toString(), pageWidth - 20, pageHeight - 12, 8, 'normal', 'right', [100, 100, 100]);

    // Save
    const periodSuffix = timePeriod === 'week' ? 'week' :
        timePeriod === 'month' ? 'month' :
            timePeriod === 'year' ? 'year' : 'all-time';
    doc.save(`money-tracker-${periodSuffix}-${Date.now()}.pdf`);
}
