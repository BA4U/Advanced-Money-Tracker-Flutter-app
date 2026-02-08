import fs from 'fs';
import path from 'path';

// Read .env to get the key manually
const envPath = path.resolve(process.cwd(), '.env');
const envContent = fs.readFileSync(envPath, 'utf-8');
const match = envContent.match(/VITE_GEMINI_API_KEY=(.*)/);
const API_KEY = match ? match[1].trim() : null;

if (!API_KEY) {
    console.error('Could not find API_KEY in .env');
    process.exit(1);
}

console.log('Using API Key:', API_KEY.substring(0, 10) + '...');

async function listModels() {
    console.log('Attempting to list models via REST API...');
    const url = `https://generativelanguage.googleapis.com/v1beta/models?key=${API_KEY}`;

    try {
        const response = await fetch(url);
        const data = await response.json();

        if (!response.ok) {
            console.error('REST API Error:', JSON.stringify(data, null, 2));
            return;
        }

        console.log('✅ REST API Success! Available Models:');
        if (data.models) {
            data.models.forEach(m => {
                if (m.supportedGenerationMethods && m.supportedGenerationMethods.includes('generateContent')) {
                    console.log(`- ${m.name}`);
                }
            });
        } else {
            console.log('No models found in response.');
        }

    } catch (e) {
        console.error('Fatal Script Error:', e);
    }
}

listModels();
