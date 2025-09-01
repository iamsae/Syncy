
import { GoogleGenAI } from "@google/genai";

// Ensure the API key is available from environment variables
if (!process.env.API_KEY) {
    console.error("API_KEY environment variable not set.");
}

const ai = new GoogleGenAI({ apiKey: process.env.API_KEY! });

/**
 * Generates a detailed and artistic prompt for a text-to-image model based on a user's theme.
 * @param theme A simple theme provided by the user (e.g., "forest", "city").
 * @returns A promise that resolves to a detailed prompt string.
 */
export const generateWallpaperPrompt = async (theme: string): Promise<string> => {
  try {
    const prompt = `Based on the user's theme "${theme}", create a short, highly descriptive, and artistic prompt for a text-to-image model to generate a beautiful wallpaper. Focus on visual details, mood, and composition. The prompt should be a single phrase or sentence. For example, if the theme is "forest", a good prompt would be "Enchanting misty forest at dawn with sunbeams filtering through ancient trees".`;

    const response = await ai.models.generateContent({
        model: 'gemini-2.5-flash',
        contents: prompt,
        config: {
            temperature: 0.9,
            topP: 0.95,
            thinkingConfig: { thinkingBudget: 0 } // Use 0 for low-latency tasks
        }
    });

    // Clean up the response, removing quotes and extra whitespace
    const detailedPrompt = response.text.trim().replace(/"/g, '');
    return detailedPrompt;

  } catch (error) {
    console.error("Error generating wallpaper prompt with Gemini:", error);
    // Provide a fallback prompt if the API call fails
    return `A beautiful high-resolution photograph of ${theme}`;
  }
};
